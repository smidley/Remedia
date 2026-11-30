// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaHeroPreviewTests.swift
//  RemediaTests
//
//  The clips a top picture can preview: which ones a title has on its Jellyfin server,
//  in what order, and the address one plays from. Then the player: when a title's clips play, how
//  one gives way to the next, and what the page is told. For a title that has both, the trailer
//  plays first, and then the theme videos.
//

import AVFoundation
import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaHeroPreviewTests: XCTestCase {
    private let server = FakeJellyfinServer()
    private let ref = MediaItemRef(providerID: "jellyfin:srv", itemID: "film")

    private func clip(_ id: String, _ kind: RemediaHeroClip.Kind) -> RemediaHeroClip {
        .init(ref: .init(providerID: ref.providerID, itemID: id), kind: kind)
    }

    private func provider(baseURL: URL = JellyfinFixtures.baseURL) -> JellyfinProvider {
        JellyfinProvider(serverID: "srv", displayName: "Test", userID: "user",
                         client: JellyfinClient(baseURL: baseURL, token: "tok", transport: server.transport))
    }

    private func items(_ json: String) -> [JFItem] { JellyfinFixtures.decode(json) }

    private func asked(_ suffix: String) -> Bool {
        server.requests.contains { $0.url?.path.hasSuffix(suffix) == true }
    }

    // MARK: - Which clips, and in what order

    func test_theShortestTrailerLeads_thenEveryThemeOnce_andNeverTheTitleItself() {
        let trailers = items(#"""
        [{"Id":"long","RunTimeTicks":1200000000},{"Id":"short","RunTimeTicks":200000000},
         {"Id":"unknown"},{"Id":"film"},{"Id":""},{}]
        """#)
        let themes = items(#"[{"Id":"theme1"},{"Id":"short"},{"Id":"theme2"},{"Id":"theme1"}]"#)

        let clips = RemediaHeroClip.ordered(trailers: trailers, themes: themes, providerID: ref.providerID,
                                            excluding: ["film"])

        XCTAssertEqual(clips.map(\.ref.itemID), ["short", "long", "unknown", "theme1", "theme2"],
                       "the shortest trailer leads and one of no known length comes after the others, "
                       + "then the themes as the server lists them, each clip once, and never the title itself")
        XCTAssertEqual(clips.map(\.kind), [.trailer, .trailer, .trailer, .theme, .theme],
                       "a clip listed as a trailer and as a theme is a trailer")
        XCTAssertTrue(clips.allSatisfy { $0.ref.providerID == ref.providerID }, "each clip is its title's server's")
    }

    func test_aFilmsClips_areItsOwnTrailersAndThemes_eachAskedAsTheUser() async throws {
        server.respond("/Items/film", body: #"{"Id":"film","Type":"Movie","RemoteTrailers":[{"Url":"https://example.com/watch?v=remote"}]}"#)
        server.respond("/Items/film/LocalTrailers", body: #"[{"Id":"trailer"}]"#)
        server.respond("/Items/film/ThemeVideos", body: #"{"Items":[{"Id":"theme"}]}"#)

        let clips = try await provider().remediaHeroClips(for: ref)

        XCTAssertEqual(clips, [clip("trailer", .trailer), clip("theme", .theme)],
                       "a film's clips are its trailer on the server, then its theme video")
        XCTAssertEqual(server.requests.count, 3, "three requests: what the title is, its trailers, its themes")
        for index in server.requests.indices {
            XCTAssertEqual(server.requests[index].httpMethod, "GET", "listing a title's clips only reads")
            XCTAssertTrue(server.query(index).contains(URLQueryItem(name: "userId", value: "user")),
                          "each request is asked as the user, so the server lists what that user may see")
        }
        let themes = try XCTUnwrap(server.requests.firstIndex { $0.url?.path.hasSuffix("/ThemeVideos") == true },
                                   "the themes were asked for")
        XCTAssertTrue(server.query(themes).contains(URLQueryItem(name: "inheritFromParent", value: "true")),
                      "themes are asked for with the ones a title inherits")
    }

    func test_anEpisodesClips_andASeasons_areTheirSeriesTrailers_andTheThemesTheyInherit() async throws {
        for kind in ["Episode", "Season"] {
            server.reset()
            server.respond("/Items/film", body: #"{"Id":"film","Type":"\#(kind)","SeriesId":"show"}"#)
            server.respond("/Items/show/LocalTrailers", body: #"[{"Id":"trailer"},{"Id":"show"}]"#)
            server.respond("/Items/film/ThemeVideos", body: #"{"Items":[{"Id":"theme"}]}"#)

            let clips = try await provider().remediaHeroClips(for: ref)

            XCTAssertEqual(clips, [clip("trailer", .trailer), clip("theme", .theme)],
                           "\(kind): its clips are its series' trailer and the theme it inherits, never the series itself")
            XCTAssertFalse(asked("/Items/film/LocalTrailers"), "\(kind): it is not asked for trailers of its own")
        }
    }

    func test_aServerThatWillNotListTrailers_stillGivesTheThemes_andOneThatWillNotListThemes_theTrailers() async throws {
        server.respond("/Items/film", body: #"{"Id":"film","Type":"Movie"}"#)
        server.respond("/Items/film/LocalTrailers", status: 404)
        server.respond("/Items/film/ThemeVideos", body: #"{"Items":[{"Id":"theme"}]}"#)
        let themes = try await provider().remediaHeroClips(for: ref)
        XCTAssertEqual(themes, [clip("theme", .theme)], "trailers that cannot be listed do not hide the theme")

        server.reset()
        server.respond("/Items/film", body: #"{"Id":"film","Type":"Movie"}"#)
        server.respond("/Items/film/LocalTrailers", body: #"[{"Id":"trailer"}]"#)
        server.respond("/Items/film/ThemeVideos", status: 500)
        let trailers = try await provider().remediaHeroClips(for: ref)
        XCTAssertEqual(trailers, [clip("trailer", .trailer)], "themes that cannot be listed do not hide the trailer")
    }

    func test_aTitleWithOnlyARemoteTrailer_hasNoClips_andNeitherHasACollection() async throws {
        server.respond("/Items/film", body: #"{"Id":"film","Type":"Movie","RemoteTrailers":[{"Url":"https://example.com/watch?v=remote"}]}"#)
        server.respond("/Items/film/LocalTrailers", body: "[]")
        server.respond("/Items/film/ThemeVideos", body: "{}")
        let clips = try await provider().remediaHeroClips(for: ref)
        XCTAssertTrue(clips.isEmpty, "a trailer on a website is no clip, and the film itself is never one")
        XCTAssertTrue(server.requests.allSatisfy { $0.httpMethod == "GET" && $0.url?.host == JellyfinFixtures.baseURL.host },
                      "the title's own server is read, and nothing else is asked anything")

        server.reset()
        server.respond("/Items/film", body: #"{"Id":"film","Type":"BoxSet"}"#)
        server.respond("/Items/film/LocalTrailers", body: #"[{"Id":"trailer"}]"#)
        server.respond("/Items/film/ThemeVideos", body: #"{"Items":[{"Id":"theme"}]}"#)
        let none = try await provider().remediaHeroClips(for: ref)
        XCTAssertTrue(none.isEmpty, "only a film, a show, a season or an episode has clips: a collection has none")
        XCTAssertEqual(server.requests.count, 1, "and it is asked nothing more than what kind of title it is")
    }

    func test_aTitleOfAnotherServer_isAskedOfNobody() async throws {
        let other = MediaItemRef(providerID: "jellyfin:other", itemID: "film")
        let clips = try await provider().remediaHeroClips(for: other)
        let url = try await provider().remediaHeroURL(for: .init(ref: other, kind: .trailer))
        XCTAssertTrue(clips.isEmpty, "another server's title has no clips here")
        XCTAssertNil(url, "and another server's clip has no address here")
        XCTAssertTrue(server.requests.isEmpty, "this server is asked nothing about either")
    }

    // MARK: - The address a clip plays from

    func test_aClipsAddress_isTheServersOwnFile_behindAProxyPathToo_andNeverItsConversion() async throws {
        let base = JellyfinFixtures.baseURL.appending(path: "jellyfin")
        server.respond("/Items/trailer/PlaybackInfo", body: #"""
        {"MediaSources":[{"Id":"source","SupportsDirectPlay":true,"TranscodingUrl":"/bad/master.m3u8"}],"PlaySessionId":"session"}
        """#)

        let answer = try await provider(baseURL: base).remediaHeroURL(for: clip("trailer", .trailer))

        let url = try XCTUnwrap(answer, "a clip the server can hand over as it is has an address")
        XCTAssertEqual(url.path, base.path + "/Videos/trailer/stream", "it is the clip's own file, under the server's path")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertTrue(query.contains(URLQueryItem(name: "static", value: "true")), "the file as it is")
        XCTAssertTrue(query.contains(URLQueryItem(name: "mediaSourceId", value: "source")), "of the source the server named")
        XCTAssertTrue(query.contains(URLQueryItem(name: "ApiKey", value: "tok")), "with the user's own token")
        XCTAssertFalse(query.contains { $0.name.lowercased() == "playsessionid" }, "no play session is opened for it")
        XCTAssertFalse(url.absoluteString.contains("master.m3u8"), "the server's conversion is never its address")

        XCTAssertEqual(server.requests.count, 1, "one request: nothing reports playback, and nothing cleans up after it")
        XCTAssertEqual(server.requests[0].httpMethod, "POST", "the server is asked how the clip can play")
        let body = server.jsonBody(0)
        XCTAssertEqual(body["UserId"] as? String, "user", "asked as the user")
        XCTAssertEqual(body["EnableTranscoding"] as? Bool, false, "with conversion switched off")
        XCTAssertEqual(body["StartTimeTicks"] as? Int, 0, "from its start")
        XCTAssertEqual(body["SubtitleStreamIndex"] as? Int, -1, "with no subtitles")
    }

    func test_aClipThatCannotPlayAsItIs_hasNoAddress_andNoConversionIsStarted() async throws {
        server.respond("/Items/trailer/PlaybackInfo", body: #"{"MediaSources":[{"Id":"source","SupportsDirectPlay":false,"TranscodingUrl":"/master.m3u8"}]}"#)
        let converted = try await provider().remediaHeroURL(for: clip("trailer", .trailer))
        XCTAssertNil(converted, "a clip the server would have to convert has no address")
        XCTAssertEqual(server.requests.count, 1, "and nothing more is asked, so no conversion is started")

        server.reset()
        server.respond("/Items/trailer/PlaybackInfo", body: #"{"MediaSources":[],"ErrorCode":"NotAllowed"}"#)
        let refused = try await provider().remediaHeroURL(for: clip("trailer", .trailer))
        XCTAssertNil(refused, "a clip the server offers this user no source for has no address either")
    }

    /// Apple's player, which a top picture plays its clips in, shows a picture for HEVC under the
    /// sample entry hvc1 (Dolby Vision's dvh1) and none for hev1. A Jellyfin server offers both as
    /// the file is: its answer does not look at the tag (measured on 12.4.0, and seen in the
    /// simulator). So a clip under another tag has no address and is passed over like one the server
    /// would have to convert, and the title's next clip plays. Fails when an hev1 clip is handed to
    /// the player (nothing shows, and the title's theme video never plays), or when the tag keeps a
    /// clip the player takes from playing.
    func test_anHEVCClipUnderATagApplesPlayerRefuses_hasNoAddress_andEveryOtherClipHasOne() async throws {
        func address(_ picture: String) async throws -> URL? {
            server.reset()
            server.respond("/Items/trailer/PlaybackInfo", body: #"""
            {"MediaSources":[{"Id":"source","SupportsDirectPlay":true,"MediaStreams":[{"Type":"Audio","Codec":"aac","CodecTag":"mp4a"},\#(picture)]}]}
            """#)
            return try await provider().remediaHeroURL(for: clip("trailer", .trailer))
        }

        for tag in ["hev1", "HEV1", "dvhe"] {
            let refused = try await address(#"{"Type":"Video","Codec":"hevc","CodecTag":"\#(tag)"}"#)
            XCTAssertNil(refused, "HEVC under \(tag) shows no picture in Apple's player, so it has no address")
        }
        for picture in [#"{"Type":"Video","Codec":"hevc","CodecTag":"hvc1"}"#, #"{"Type":"Video","Codec":"hevc","CodecTag":"dvh1"}"#,
                        #"{"Type":"Video","Codec":"hevc"}"#, #"{"Type":"Video","Codec":"h264","CodecTag":"avc1"}"#] {
            let taken = try await address(picture)
            XCTAssertNotNil(taken, "\(picture) has an address: only a tag known to show nothing is passed over")
        }

        server.reset()
        server.respond("/Items/trailer/PlaybackInfo", body: #"""
        {"MediaSources":[{"Id":"first","SupportsDirectPlay":true,"MediaStreams":[{"Type":"Video","Codec":"hevc","CodecTag":"hev1"}]},
         {"Id":"second","SupportsDirectPlay":true,"MediaStreams":[{"Type":"Video","Codec":"h264","CodecTag":"avc1"}]}]}
        """#)
        let other = try await provider().remediaHeroURL(for: clip("trailer", .trailer))
        let version = URLComponents(url: try XCTUnwrap(other, "a clip with a version the player shows has an address"),
                                    resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertTrue(version.contains(URLQueryItem(name: "mediaSourceId", value: "second")),
                      "of a clip's two versions, it is the one Apple's player shows a picture for")
    }

    /// A Jellyfin server hands a clip over as it is only when the file's bitrate is no higher than
    /// the one the request names, and a clip is never converted, so a file over the limit plays
    /// nowhere. The limit was 20 Mbit/s and is 60, so that larger theme videos play. One request
    /// serves a top picture's clips, trailers too, and a title's own page. Pins the marked line in
    /// `JFPlaybackInfoRequest.themeVideo`. Fails when a clip is asked for at another limit, in the
    /// request or in its profile, by either way.
    func test_aClipIsAskedFor_atUpToSixtyMegabitsASecond_inATopPicture_andOnATitlesOwnPage() async throws {
        let direct = #"{"MediaSources":[{"Id":"source","SupportsDirectPlay":true}]}"#
        server.respond("/Items/trailer/PlaybackInfo", body: direct)
        server.respond("/Items/film/ThemeVideos", body: #"{"Items":[{"Id":"theme"}]}"#)
        server.respond("/Items/theme/PlaybackInfo", body: direct)

        _ = try await provider().remediaHeroURL(for: clip("trailer", .trailer))
        _ = try await provider().themeVideoURL(for: ref)

        let asked = server.requests.indices.filter { server.requests[$0].url?.path.hasSuffix("/PlaybackInfo") == true }
        XCTAssertEqual(asked.count, 2, "premise: each way asks the server once how its clip can play")
        for index in asked {
            let path = server.requests[index].url?.path ?? "?"
            let body = server.jsonBody(index)
            let profile = body["DeviceProfile"] as? [String: Any]
            XCTAssertEqual((body["MaxStreamingBitrate"] as? NSNumber)?.intValue, 60_000_000,
                           "\(path): a clip of up to 60 Mbit/s is asked for as it is")
            XCTAssertEqual((profile?["MaxStreamingBitrate"] as? NSNumber)?.intValue, 60_000_000,
                           "\(path): and its profile says the same, which is what the server goes by when the request names none")
        }
    }
}

// MARK: - The hero's player

/// What a test's stand-in server was asked, and what the hero's page was told.
@MainActor
private final class Told {
    /// The titles asked for their clips, in order.
    var asked: [String] = []
    /// Each change of whether the page stays, in order.
    var held: [Bool] = []
    /// Whether a clip's picture was showing when the page was first told to stay.
    var shownWhenHeld = false
    /// How often the page was told to move on to its next title.
    var movedOn = 0
}

extension RemediaHeroPreviewTests {
    /// A copy of the fixture clip, two seconds of test bars, under a name of the test's own: what the
    /// player holds then says which clip plays. The fixture's sound track can be heard (a tone, mean
    /// -21 dB), and it plays muted. **A test that switches sound on asks for the `silent` copy**, so a
    /// test run makes no sound: the same picture with a sound track of silence (max -91 dB), made with
    /// `ffmpeg -v error -i hero-theme.mp4 -map 0:v:0 -map 0:a:0 -c:v copy -af volume=0 -c:a aac -b:a 32k
    /// -movflags +faststart -map_metadata -1 -fflags +bitexact -flags:a +bitexact hero-theme-silent.mp4`.
    private func file(_ name: String, silent: Bool = false) throws -> URL {
        let bundle = Bundle(for: Self.self), clip = silent ? "hero-theme-silent" : "hero-theme"
        let fixture = try XCTUnwrap(bundle.url(forResource: clip, withExtension: "mp4")
            ?? bundle.url(forResource: clip, withExtension: "mp4", subdirectory: "Fixtures"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appendingPathComponent("\(name).mp4")
        try FileManager.default.copyItem(at: fixture, to: copy)
        return copy
    }

    /// A page on the simulator's screen: UIKit attaches no animation to a view whose window is on no screen.
    private func page() throws -> UIViewController {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = UIViewController()
        window.rootViewController = page
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        return page
    }

    /// The hero's preview over a page of the test's own, showing the title `ref`, with focus on the top
    /// picture unless `focused` says otherwise. `place` says what it is a preview for: a top picture,
    /// unless it says a title's own page. The title's clips are `clips`: each plays from a copy of
    /// the fixture under its own id. One whose id starts "mkv" is a clip its server cannot play as the
    /// file is, and one whose id starts "slow" a clip its server takes half a minute to say anything of.
    /// `silent` clips are copies of the fixture with no sound to hear: for a test that switches sound on.
    private func preview(of clips: [RemediaHeroClip], rest: Duration = .zero, cut: TimeInterval = 45,
                         still: Duration = .seconds(3), start: Duration = .seconds(15), lead: TimeInterval? = nil,
                         focused: Bool = true, silent: Bool = false,
                         in place: RemediaHeroPreview.Place = .topPicture) throws -> (hero: RemediaHeroPreview, told: Told) {
        let told = try handing(clips, rest: rest, cut: cut, still: still, start: start, lead: lead, silent: silent)
        let hero = RemediaHeroPreview(in: place)
        hero.focused = focused
        hero.onHold = { [weak hero] held in
            if held, told.held.isEmpty { told.shownWhenHeld = hero?.view.backdrop.layer.isReadyForDisplay == true }
            told.held.append(held)
        }
        hero.onDone = { told.movedOn += 1 }
        let host = try page(), view = hero.view
        view.frame = CGRect(x: 0, y: 0, width: 640, height: 360)
        host.view.addSubview(view)
        view.configure(item: ref, host: host)
        view.setActive(true)
        addTeardownBlock { @MainActor in view.setActive(false) }   // the view, so a test can let its preview go
        return (hero, told)
    }

    /// Hands every preview `clips` as any title's, as `preview(of:)` says, until the test is over, with
    /// the app in front and the system allowing video. What it returns says which titles were asked for.
    private func handing(_ clips: [RemediaHeroClip], rest: Duration = .zero, cut: TimeInterval = 45,
                         still: Duration = .seconds(3), start: Duration = .seconds(15), lead: TimeInterval? = nil,
                         silent: Bool = false) throws -> Told {
        let told = Told()
        let was = (RemediaHeroPreview.rest, RemediaHeroPreview.cut, RemediaHeroPreview.still, RemediaHeroPreview.start,
                   RemediaHeroPreview.lead, RemediaHeroPreview.clips, RemediaHeroPreview.address,
                   HostPlatform.isForeground, HostPlatform.allowsVideoPreviews)
        addTeardownBlock { @MainActor in
            (RemediaHeroPreview.rest, RemediaHeroPreview.cut, RemediaHeroPreview.still, RemediaHeroPreview.start,
             RemediaHeroPreview.lead, RemediaHeroPreview.clips, RemediaHeroPreview.address,
             HostPlatform.isForeground, HostPlatform.allowsVideoPreviews) = was
        }
        var files: [String: URL] = [:]
        for clip in clips where !clip.ref.itemID.hasPrefix("mkv") { files[clip.ref.itemID] = try file(clip.ref.itemID, silent: silent) }
        (RemediaHeroPreview.rest, RemediaHeroPreview.cut, RemediaHeroPreview.still, RemediaHeroPreview.start) = (rest, cut, still, start)
        if let lead { RemediaHeroPreview.lead = lead }
        RemediaHeroPreview.clips = { title, _ in
            told.asked.append(title.itemID)
            return clips
        }
        RemediaHeroPreview.address = { [files] clip in
            if clip.ref.itemID.hasPrefix("slow") { try await Task.sleep(for: .seconds(30)) }
            return files[clip.ref.itemID]
        }
        HostPlatform.isForeground = { true }
        HostPlatform.allowsVideoPreviews = { true }
        return told
    }

    /// The clip a theme-video view's player holds, by the name its test gave it, or nil while it holds none.
    private func playing(_ view: ThemeVideoBackdropView) -> String? {
        (view.backdrop.layer.player?.currentItem?.asset as? AVURLAsset)?.url.deletingPathExtension().lastPathComponent
    }

    /// Whether a theme-video view has let its player go: nothing is over the artwork.
    private func letGo(_ view: ThemeVideoBackdropView) -> Bool { view.backdrop.layer.player == nil }

    /// Every clip plays once, and the fixture is two seconds long. For a test that has focus or a
    /// window to move while one clip plays on, the clip in hand plays at a quarter of its speed.
    private func slowed(_ view: ThemeVideoBackdropView) {
        view.backdrop.layer.player?.rate = 0.25
    }

    /// Waits, six seconds at most, until `arrived`, and says `what` when it never does.
    private func until(_ what: String, _ arrived: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while !arrived(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(arrived(), what, file: file, line: line)
    }

    /// For a title that has both, the trailer plays first, and then the theme videos. The top
    /// picture then moves on: each clip plays once, then the next title. Fails when a clip comes round again,
    /// when the theme never follows the trailer, or when the page is not told once that the clips are over.
    func test_aTitleRestedOn_playsItsTrailer_thenItsThemeVideo_eachOnce_andThenThePageIsToldToMoveOn() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)])

        await until("the trailer plays first") { playing(hero.view) == "trailer" }
        XCTAssertEqual(told.movedOn, 0, "the page stays while the title's clips play")
        await until("then the theme video, once the trailer has played once") { playing(hero.view) == "theme" }
        XCTAssertEqual(told.movedOn, 0, "and still stays")
        await until("and after the theme video, nothing: back to the artwork") { letGo(hero.view) }

        XCTAssertEqual(told.movedOn, 1, "the page is told once that the title's clips have played")
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(letGo(hero.view), "no clip plays a second time")
        XCTAssertEqual(told.movedOn, 1, "and the page is not told again")
        XCTAssertEqual(told.asked, ["film"], "the title was asked for its clips once")
    }

    /// A trailer starts after three seconds of focus. Nothing is asked of the
    /// server before that, and a title left sooner is never asked about. Fails when the lookup starts
    /// with the title, or when a title that is left and come back to does not rest its whole time again.
    func test_nothingIsAskedOfTheServer_untilTheTitleHasBeenRestedOn_andATitleLeftSoonerIsNeverAskedAbout() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer)], rest: .milliseconds(500))

        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(told.asked, [], "nothing in the title's first moments")
        hero.view.setActive(false)   // as a page change, a page over it, or the app leaving does
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(told.asked, [], "a title left before its rest is over is never asked about")

        hero.view.setActive(true)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(told.asked, [], "back on the title, its rest begins anew")
        await until("and once rested on, the title is asked for its clips") { told.asked == ["film"] }
        await until("and its trailer plays") { playing(hero.view) == "trailer" }
    }

    /// A preview is for a title the viewer rests on in the top picture. Fails when a clip plays with focus
    /// elsewhere (the sidebar, say), when it plays on after focus has left, when the page is still told
    /// to stay once its clip was let go (its own eight seconds would never run again), when it is told
    /// to move on by a clip nobody watches, or when focus coming back does not start the title over.
    func test_focusOffTheHero_playsNothing_andFocusComingBack_startsTheTitleOverWithItsTrailer() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)], focused: false)

        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(told.asked, [], "with focus off the hero the title is not asked about")
        XCTAssertTrue(letGo(hero.view), "and nothing plays")

        hero.focused = true
        await until("with focus on the hero its trailer plays, and the page is told to stay") {
            playing(hero.view) == "trailer" && told.held == [true]
        }
        hero.focused = false
        await until("focus leaving lets the clip go") { letGo(hero.view) }
        XCTAssertEqual(told.held, [true, false], "and its page, whose own eight seconds run again")
        try await Task.sleep(for: .milliseconds(2500))   // longer than the trailer would have played
        XCTAssertTrue(letGo(hero.view), "the theme video does not follow a trailer nobody is watching")
        XCTAssertEqual(told.movedOn, 0, "and the page is not told to move on")

        hero.focused = true
        await until("focus coming back starts the title over, with its trailer") { playing(hero.view) == "trailer" }
        XCTAssertEqual(told.asked, ["film", "film"], "as a new visit: the title is asked for its clips again")
    }

    /// The launch film covers the app's first five seconds, and Home takes focus beneath it. A clip
    /// that started there would be a second player, with a sound track of its own, under a film
    /// nobody can see past: it competes with the film's last seconds and its zoom. Fails when the
    /// title is asked for its clips, or a clip plays, while the film's player is alive, or when the
    /// title does not start over once the film has gone.
    func test_whileTheLaunchFilmIsUp_aTopPictureAsksForNoClip_andOnceTheFilmHasGone_theTitleStartsOver() async throws {
        let launch = try launchFilmUp()
        let (hero, told) = try preview(of: [clip("trailer", .trailer)])

        try await Task.sleep(for: .milliseconds(900))   // three of the theme player's looks
        XCTAssertEqual(told.asked, [], "the title was asked for its clips beneath the launch film")
        XCTAssertTrue(letGo(hero.view), "a clip plays beneath the launch film")

        launch.end(.pressed)   // its cover fades, and its player goes with it
        await until("once the film has gone the title is asked for its clips") { told.asked == ["film"] }
        await until("and its trailer plays") { playing(hero.view) == "trailer" }
    }

    /// Beneath the launch film the top picture's eight seconds do not run either. Home takes focus
    /// there about a second after the app starts, so most of them would be gone before the picture can
    /// be seen, and its title's clip, which waits for the film, would lose to them. They begin when the
    /// film has gone. Fails when the page's time runs beneath the film, or when nothing starts it once
    /// the film has gone, which would keep the top picture on its first title for good.
    func test_whileTheLaunchFilmIsUp_theTopPicturesEightSecondsDoNotRun_andBeginOnceTheFilmHasGone() async throws {
        let launch = try launchFilmUp()
        let cell = HeroOverlayCell(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        cell.configure(withMediaItems: .init(items: [film("first"), film("second")], initialIndex: 0,
                                             onIndexChanged: { _, _, _ in }, onPlay: { _ in }, onInfo: { _ in }))
        try page().view.addSubview(cell)
        let top = cell.overlay
        func timer() throws -> Timer? {
            try XCTUnwrap(Mirror(reflecting: top).children.first { $0.label == "autoAdvanceTimer" },
                          "the top picture keeps its timer under another name").value as? Timer
        }
        XCTAssertNotNil(try timer(), "premise: with two titles, at the page's top, its eight seconds run")

        let hero = RemediaHeroPreview()
        hero.bind(to: top)
        XCTAssertNil(try timer(), "the top picture's eight seconds run beneath the launch film")

        launch.end(.pressed)   // its cover fades, and its player goes with it
        await until("once the film has gone the eight seconds run") { (try? timer()) != nil }
    }

    /// The launch film, up over a page as at the app's start, with no sound. It is ended, and the
    /// app's own put back, when the test is over.
    private func launchFilmUp() throws -> RemediaLaunchClip {
        let armed = RemediaLaunchClip.current
        let launch = RemediaLaunchClip(sound: false, reduceMotion: { false }, soundElsewhere: { false })
        addTeardownBlock { @MainActor in
            launch.end(.left)
            RemediaLaunchClip.current = armed
        }
        RemediaLaunchClip.current = launch
        launch.appear(over: try XCTUnwrap(try page().view.window))
        XCTAssertNotNil(launch.player, "no launch film went up: this test would show nothing")
        return launch
    }

    /// The top picture holds its page only while something is
    /// actually playing. Fails when the page is told to stay before a clip's picture shows (during the
    /// rest or the lookup, where a slow server would hold it), or is not let go when the last clip is
    /// over: it is let go as it is told to move on, while that clip's picture is still going, so the
    /// next title's eight seconds start with the title.
    func test_thePageIsToldToStay_onlyOnceAClipsPictureShows_andIsLetGoWhenTheLastClipIsOver() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)])

        await until("the page is told to stay") { told.held == [true] }
        XCTAssertTrue(told.shownWhenHeld, "and a clip's picture was showing by then")
        await until("the theme video follows") { playing(hero.view) == "theme" }
        XCTAssertEqual(told.held, [true], "between the title's clips the page stays, with no word in between")
        await until("the last clip is over, and the page is told to move on") { told.movedOn == 1 }
        XCTAssertEqual(told.held, [true, false], "the page is let go as it is told, not once the clip's picture has gone")
        await until("the clip's picture gone, it is let go") { letGo(hero.view) }
        XCTAssertEqual(told.held, [true, false], "and the page is told nothing more")
    }

    /// The trailer plays first, and then the theme videos. One
    /// trailer: a title's other trailers are there to stand in for one its server cannot play as the
    /// file is. Fails when a second trailer follows the first.
    func test_aTitleWithTwoTrailers_playsOneOfThem_thenItsThemeVideo() async throws {
        let (hero, told) = try preview(of: [clip("short", .trailer), clip("long", .trailer), clip("theme", .theme)])
        var played: [String] = []

        await until("the title's clips are over") {
            if let name = playing(hero.view), played.last != name { played.append(name) }
            return told.movedOn == 1
        }

        XCTAssertEqual(played, ["short", "theme"], "its shortest trailer, then its theme video, and no second trailer")
    }

    /// A picture that stands still ends the visit on the artwork, and the page's own eight seconds
    /// take over: a page is never kept on a clip that has stopped (one that stops arriving, a player
    /// the system pauses). Fails when a clip that plays is taken for one that stands still, when a
    /// stopped clip keeps its page, when the title's next clip follows it, or when the page is told to
    /// move on by it.
    func test_aClipWhosePictureStandsStill_endsTheVisitOnTheArtwork_andLeavesThePageToItsOwnTimer() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)], still: .milliseconds(300))

        await until("the trailer plays on, for longer than a picture may stand still") {
            playing(hero.view) == "trailer" && (hero.view.backdrop.layer.player?.currentTime().seconds ?? 0) > 0.9
        }
        XCTAssertEqual(told.held, [true], "premise: while its picture moves, the page stays")

        hero.view.backdrop.layer.player?.pause()   // its picture stands still, as when a clip stops arriving
        await until("the clip is let go") { letGo(hero.view) }
        XCTAssertEqual(told.held, [true, false], "and the page, for its own timer")
        try await Task.sleep(for: .milliseconds(2500))   // longer than the trailer would have played
        XCTAssertTrue(letGo(hero.view), "the title's next clip does not follow one that stopped")
        XCTAssertEqual(told.movedOn, 0, "and the page is not told to move on by it")
    }

    /// A clip whose first picture comes and that does not begin to move: its player is stopped as it
    /// is handed the clip.
    private func stoppedAsItIsHanded(_ hero: RemediaHeroPreview) {
        let handed = hero.view.backdrop.remediaClip
        hero.view.backdrop.remediaClip = { [weak hero] looper in
            handed?(looper)
            hero?.view.backdrop.layer.player?.pause()
        }
    }

    /// A clip that has not begun to move is not one that stands still: it may still be loading, on a
    /// link slower than a test's. It keeps no page until its picture moves, so the page's own eight
    /// seconds go on; once it moves the page stays, and from then on it may stand still no longer than
    /// any clip. Fails when a first picture that waits is ended as one that stopped, when it keeps its
    /// page, or when a clip that waited and then moves keeps no page or is never held to standing still.
    func test_aClipThatHasNotBegunToMove_isGivenLonger_andKeepsNoPage_untilItDoes() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer)], still: .milliseconds(200))
        stoppedAsItIsHanded(hero)

        await until("its first picture shows") { hero.view.backdrop.layer.isReadyForDisplay }
        XCTAssertFalse((hero.view.backdrop.layer.player?.currentTime().seconds ?? 0) > 0, "premise: it has not begun")
        try await Task.sleep(for: .milliseconds(700))   // longer than a picture may stand still
        XCTAssertEqual(playing(hero.view), "trailer", "a clip that has not begun is not taken for one that stopped")
        XCTAssertEqual(told.held, [], "and it keeps no page before its picture moves")

        hero.view.backdrop.layer.player?.play()
        await until("once its picture moves, the page stays") { told.held.first == true }
        hero.view.backdrop.layer.player?.pause()
        await until("and standing still from then on, it is let go as any clip that stopped") { letGo(hero.view) }
    }

    /// A clip that never begins to move is let go once it has had the time the theme player gives a
    /// clip to show its first picture, having kept no page. Fails when one that never begins keeps
    /// its place for good, keeps its page, or has the page told to move on.
    func test_aClipThatNeverBeginsToMove_isLetGo_havingKeptNoPage() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer)])
        stoppedAsItIsHanded(hero)

        await until("its first picture shows") { hero.view.backdrop.layer.isReadyForDisplay }
        XCTAssertFalse((hero.view.backdrop.layer.player?.currentTime().seconds ?? 0) > 0, "premise: it has not begun")
        RemediaHeroPreview.start = .milliseconds(500)   // its time to begin runs out: read at each tick of its clock

        await until("it is let go") { letGo(hero.view) }
        XCTAssertEqual(told.held, [], "having kept no page")
        XCTAssertEqual(told.movedOn, 0, "and the page is not told to move on by it")
    }

    /// A clip that stands still while its picture goes for the title's next clip is not one that
    /// stopped: the next clip is named, and plays. Before, a next clip named just
    /// before a picture had stood still too long was dropped in the middle of its dissolve, with a
    /// cut to the artwork. Fails when a clip that is giving way is still held to standing still.
    func test_aClipThatStandsStill_whileItsPictureGoesForItsNextClip_stillGivesWayToIt() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "with Reduce Motion no clip plays at all")
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)])
        // As its picture begins to go for the theme video the trailer is stopped, as a clip that has
        // reached its end, and from then on a picture may stand still for a moment only.
        var stopped: [String?] = []
        let fades = hero.view.backdrop.remediaFadesOut
        hero.view.backdrop.remediaFadesOut = { [weak hero] end in
            guard fades?(end) == true else { return false }
            if let hero, stopped.isEmpty {
                stopped.append(self.playing(hero.view))
                hero.view.backdrop.layer.player?.pause()
                RemediaHeroPreview.still = .milliseconds(100)
            }
            return true
        }

        await until("the theme video follows") { playing(hero.view) == "theme" }
        XCTAssertEqual(stopped, ["trailer"], "premise: the trailer was stopped as its picture began to go")
        XCTAssertEqual(told.held, [true], "and the page stays through it")
    }

    /// A title's next clip is waited for no longer than a picture may stand still: a server slow to
    /// say where it plays from does not keep the page on a clip that is over. Fails when it does.
    func test_aNextClipItsServerIsSlowToName_doesNotKeepThePage_onAClipThatIsOver() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("slow-theme", .theme)], still: .milliseconds(400))

        await until("the trailer plays, and the page is told to stay") { playing(hero.view) == "trailer" && told.held == [true] }
        var reached = 0.0
        await until("the trailer over and its next clip not named, the visit ends on the artwork") {
            if let time = hero.view.backdrop.layer.player?.currentTime().seconds, time.isFinite { reached = max(reached, time) }
            return letGo(hero.view)
        }
        XCTAssertGreaterThan(reached, 1.5, "the trailer played to its end first: it was not let go early")
        XCTAssertEqual(told.held, [true, false], "and the page is let go, for its own timer")
        XCTAssertEqual(told.movedOn, 0, "it is not told to move on: the title's clips have not all played")
    }

    /// A clip gives way a moment before its end, so its picture has dissolved by then. One whose end
    /// the clock does not see (a length nobody knows) gives way once it has played to its end: its
    /// looper counts that round, though the clip is not left to come round. So a page is never kept on a
    /// clip that is over. Fails when such a clip's end goes unseen, and the visit ends on the artwork.
    func test_aClipWhoseEndTheClockDoesNotSee_givesWayOnceItHasPlayedToItsEnd() async throws {
        // The clock would wait a minute past each clip's end: it sees none.
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)], lead: -60)

        await until("the trailer plays") { playing(hero.view) == "trailer" }
        await until("played to its end, it gives way to the theme video") { playing(hero.view) == "theme" }
        await until("which gives way the same way, and the page is told to move on") { told.movedOn == 1 }
    }

    /// A top picture's clip plays once, so nothing is made ready for it to come round: from the moment
    /// its picture moves its player holds that one item. A player left to loop makes the clip's next
    /// round ready about a second before its end. For a file larger than the player keeps in memory
    /// that pulled the kept part back to the file's start, so the clip froze about a second short of
    /// its end and gave way late (read in the simulator's log of a made-up 4K clip of 50 MB, 2026-11-19).
    /// Fails when a clip is left to loop until it gives way.
    func test_aTopPicturesClip_isNotMadeReadyToComeRound_itsPlayerHoldsThatOneClip() async throws {
        let (hero, _) = try preview(of: [clip("theme", .theme)])
        // Read as the page is first told to stay, which is as the clip's picture is first seen to move.
        var held: [Int?] = []
        let told = hero.onHold
        hero.onHold = { [weak hero] holds in
            told?(holds)
            if holds { held.append((hero?.view.backdrop.layer.player as? AVQueuePlayer)?.items().count) }
        }

        await until("the clip's picture moves, and the page is told to stay") { !held.isEmpty }
        XCTAssertEqual(held, [1], "its player holds the clip once: no next round is waiting to be made ready")
    }

    /// A page that has gone lets its preview go at once, though the server has not yet said where the
    /// title's next clip plays from. Fails when that wait keeps the preview, and its player, alive.
    func test_aPreviewWhosePageHasGone_isLetGo_thoughItsNextClipIsStillWaitedFor() async throws {
        var made: RemediaHeroPreview? = try preview(of: [clip("trailer", .trailer), clip("slow-theme", .theme)],
                                                    still: .seconds(30)).hero
        weak var kept = made
        let view = try XCTUnwrap(made?.view)
        await until("the trailer has played, and its next clip is waited for") {
            (view.backdrop.layer.player?.currentTime().seconds ?? 0) > 1.6
        }

        view.removeFromSuperview()
        made = nil

        await until("the preview is let go") { kept == nil }
    }

    /// A title with no trailer and no theme video shows its picture, and the page's own eight seconds
    /// run as they always did. Fails when such a title holds its page, or is told to move on by the preview.
    func test_aTitleWithNoClips_orNoneItsServerCanPlayAsItIs_playsNothing_andLeavesThePageToItsOwnTimer() async throws {
        for clips in [[], [clip("mkv-trailer", .trailer), clip("mkv-theme", .theme)]] {
            let (hero, told) = try preview(of: clips)

            await until("the title is asked for its clips") { told.asked == ["film"] }
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertTrue(letGo(hero.view), "nothing plays for \(clips.map(\.ref.itemID))")
            XCTAssertEqual(told.held, [], "the page is never told to stay")
            XCTAssertEqual(told.movedOn, 0, "nor to move on: its own timer does that")
            hero.view.setActive(false)
        }
    }

    /// A clip the server would have to convert is passed over, wherever it stands among the title's
    /// clips. Fails when one of them ends the title's preview, or stops the clips after it from playing.
    func test_aClipTheServerCannotPlayAsItIs_isPassedOver_andTheNextOnePlays() async throws {
        let (hero, told) = try preview(of: [clip("mkv-teaser", .trailer), clip("trailer", .trailer),
                                            clip("mkv-theme", .theme), clip("theme", .theme)])

        await until("the first trailer the server can play as it is") { playing(hero.view) == "trailer" }
        await until("then the first such theme video") { playing(hero.view) == "theme" }
        await until("then nothing") { letGo(hero.view) }
        XCTAssertEqual(told.movedOn, 1, "and the page is told to move on")
    }

    /// A trailer is kept very short, under a minute: one longer than 45 seconds is cut there. A
    /// theme video plays to its end. Fails when a long trailer plays past the cut, or when a theme
    /// video is cut too.
    func test_aTrailerLongerThanTheCut_givesWayThere_andAThemeVideoPlaysToItsEnd() async throws {
        let (hero, _) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)], cut: 1)
        var reached: [String: Double] = [:]   // how far into itself each clip was seen to play
        func watch() {
            guard let name = playing(hero.view), let time = hero.view.backdrop.layer.player?.currentTime().seconds,
                  time.isFinite else { return }
            reached[name] = max(reached[name] ?? 0, time)
        }

        await until("the trailer, the theme video, then nothing") { watch(); return reached["theme"] != nil && letGo(hero.view) }

        let trailer = try XCTUnwrap(reached["trailer"], "the trailer played"), theme = try XCTUnwrap(reached["theme"])
        // Cut, it is let go about 0.9 s in; not cut, it would play past 1.7 s.
        XCTAssertLessThan(trailer, 1.3, "a trailer of two seconds, cut at one, is gone long before its end")
        XCTAssertGreaterThan(theme, 1.2, "a theme video is not cut: it plays to its end")
    }

    // MARK: - The top picture's part

    /// A focus move as tvOS reports it to the views on its way.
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

    private func film(_ id: String) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: ref.providerID, itemID: id), kind: .movie, title: id, sortTitle: nil,
                  overview: nil, year: 2025, runtime: 6000, parentRef: nil, grandparentRef: nil, episodeNumber: nil,
                  seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    /// The preview plays only with focus on the top picture, and learns of focus from the top picture
    /// itself. Pins the line marked "Remedia:" in `HeroOverlayView.didUpdateFocus`.
    func test_theTopPicture_saysWhenFocusComesToIt_andWhenFocusLeaves() {
        let hero = HeroOverlayView()
        let button = UIView(), elsewhere = UIView()
        hero.addSubview(button)
        var said: [Bool] = []
        hero.remediaFocusChanged = { said.append($0) }
        XCTAssertFalse(hero.remediaHasFocus, "premise: focus is not on a top picture just made")

        hero.didUpdateFocus(in: FocusMove.make(from: elsewhere, to: button), with: UIFocusAnimationCoordinator())
        XCTAssertEqual(said, [true], "focus came to one of its buttons")
        XCTAssertTrue(hero.remediaHasFocus)

        hero.didUpdateFocus(in: FocusMove.make(from: button, to: elsewhere), with: UIFocusAnimationCoordinator())
        XCTAssertEqual(said, [true, false], "and left for the sidebar, or a row")
        XCTAssertFalse(hero.remediaHasFocus)
    }

    /// The top picture holds only while something is actually playing, and then moves on: the
    /// clips over, it goes to its next title. Pins the lines marked "Remedia:" in `HeroOverlayView`
    /// that keep its eight seconds from running while a clip's picture shows, and that move it on
    /// when it is told.
    func test_theTopPicturesEightSeconds_doNotRunWhileAClipsPictureShows_andTheClipsOverMoveItOn() throws {
        let cell = HeroOverlayCell(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        var pages: [Int] = []
        cell.configure(withMediaItems: .init(items: [film("first"), film("second")], initialIndex: 0,
                                             onIndexChanged: { page, _, _ in pages.append(page) },
                                             onPlay: { _ in }, onInfo: { _ in }))
        try page().view.addSubview(cell)
        let hero = cell.overlay
        func timer() throws -> Timer? {
            try XCTUnwrap(Mirror(reflecting: hero).children.first { $0.label == "autoAdvanceTimer" },
                          "the top picture keeps its timer under another name").value as? Timer
        }
        XCTAssertNotNil(try timer(), "premise: with two titles, at the page's top, its eight seconds run")

        hero.remediaPreviewHolds = true
        XCTAssertNil(try timer(), "they do not run while a clip's picture shows")

        hero.remediaPreviewHolds = false
        XCTAssertNotNil(try timer(), "and run again once it is gone")
        XCTAssertEqual(pages, [], "premise: the top picture is still on its first title")

        hero.remediaPreviewEnded()
        XCTAssertEqual(pages, [1], "told the title's clips are over, it moves on at once")
    }

    /// The page hands the preview its top picture each time it draws that cell, and can hand it
    /// another cell's. The preview goes by the one it was handed last: that one's eight seconds do not
    /// run under a clip that still shows, whether focus is on it says whether anything plays, and the
    /// one before it has no say any more. Fails when a top picture handed over anew is told nothing
    /// until the next change, or when one handed over before can still switch the clips on.
    func test_theTopPictureThePreviewWasHandedLast_isTheOneItGoesBy() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)])
        await until("premise: a clip's picture shows") { told.held == [true] }

        let first = HeroOverlayView(), button = UIView()
        first.addSubview(button)
        func focusOnFirst() {
            first.didUpdateFocus(in: FocusMove.make(from: UIView(), to: button), with: UIFocusAnimationCoordinator())
        }
        focusOnFirst()
        hero.bind(to: first)
        XCTAssertTrue(first.remediaPreviewHolds, "its eight seconds do not run under the clip that still shows")
        XCTAssertTrue(hero.focused, "and focus is on it, so the clip plays on")

        let second = HeroOverlayView()   // focus is not on a top picture just made
        hero.bind(to: second)
        XCTAssertFalse(hero.focused, "focus is not on the one handed over last, so nothing is to play")
        XCTAssertFalse(first.remediaPreviewHolds, "the one handed over before is let go")
        focusOnFirst()
        XCTAssertFalse(hero.focused, "and has no say any more: focus on it plays nothing")

        await until("the clip is let go") { letGo(hero.view) }
        XCTAssertFalse(second.remediaPreviewHolds, "and the eight seconds of the one handed over last run again")
    }

    // MARK: - The theme player's part

    /// The app's theme-video view over a page on screen, playing `clip` for the title, once its picture
    /// shows. `asked` counts the lookups.
    private func themeVideo(playing clip: URL, asked: Told) async throws -> ThemeVideoBackdropView {
        let view = ThemeVideoBackdropView(
            frame: CGRect(x: 0, y: 0, width: 640, height: 360),
            backdrop: ThemeBackdrop(resolve: { title in asked.asked.append(title.itemID); return clip },
                                    systemAllows: { true }, isForeground: { true }))
        let host = try page()
        host.view.addSubview(view)
        view.configure(item: ref, host: host)
        view.setActive(true)
        addTeardownBlock { @MainActor in view.setActive(false) }
        await until("the clip's picture shows") { view.backdrop.layer.opacity == 1 }
        return view
    }

    /// A title's next clip comes as a clean dissolve, built on the app's own theme player, where an
    /// earlier form cut from a clip to the artwork and on to the next clip. Pins the marked line in
    /// `ThemeBackdrop.play` that lets a clip play on while its picture goes, widened to a clip that
    /// gives way to its title's next one. Fails when the next clip cuts in, or is timed outside RemediaMotion.
    func test_aTitlesNextClip_comesAsADissolve_theOneBeforeItPlayingOnWhileItsPictureGoes() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "with Reduce Motion no clip plays at all")
        let first = try file("trailer"), second = try file("theme")
        let view = try await themeVideo(playing: first, asked: Told())
        let trailer = try XCTUnwrap(view.backdrop.layer.player)

        XCTAssertTrue(view.backdrop.remediaPlay(second), "premise: a clip is playing, so its next one is taken")

        XCTAssertTrue(view.backdrop.layer.player === trailer, "the trailer plays on while its picture goes")
        XCTAssertEqual(view.alpha, 0, "back to the artwork")
        let out = try XCTUnwrap(view.layer.animation(forKey: "opacity"), "it goes as a dissolve")
        XCTAssertEqual(out.duration, RemediaMotion.settle, accuracy: 0.001, "in a time that is RemediaMotion's")

        await until("the theme video takes the trailer's place") { playing(view) == "theme" }
        if view.alpha > 0 {
            XCTAssertEqual(view.backdrop.layer.player?.currentItem?.status, .readyToPlay,
                           "the theme video's picture comes only once it has one, not on the trailer's word")
        }
        await until("then the theme video's picture comes") { view.backdrop.layer.opacity == 1 }
        XCTAssertEqual(view.alpha, 1, "over the artwork")
        let back = try XCTUnwrap(view.layer.animation(forKey: "opacity"), "it comes as a dissolve")
        XCTAssertEqual(back.duration, RemediaMotion.settle, accuracy: 0.001, "in a time that is RemediaMotion's")
    }

    /// A title's next clip could come with no picture.
    /// A player that is let go still sends the layer it drew on its closing messages, 35 to 90 ms on
    /// (measured in the simulator, tvOS 27.2), and the last of them wiped the first picture of the clip
    /// that had taken its place there, with the layer still saying it was ready. So a title's next clip
    /// is drawn on a layer of its own, in the place of the one before. Pins the marked lines in
    /// `ThemeBackdrop.play`. Fails when the next clip is drawn on the layer the clip before it was drawn
    /// on, when its own layer is not where that one was, as large from the moment it is there and
    /// filled the same way, or when the layer it took the place of is kept: a top picture plays clips
    /// for as long as the app is open.
    func test_aTitlesNextClip_isDrawnOnALayerOfItsOwn_inThePlaceOfTheOneBeforeIt() async throws {
        let view = try await themeVideo(playing: try file("trailer"), asked: Told())
        var before: AVPlayerLayer? = view.backdrop.layer
        var sized: CGRect?   // the new layer's size as the theme video is handed over, before its page is laid out again
        view.backdrop.remediaClip = { [weak view] _ in sized = view?.backdrop.layer.frame }

        XCTAssertTrue(view.backdrop.remediaPlay(try file("theme")), "premise: a clip is playing, so its next one is taken")
        await until("the theme video takes the trailer's place") { playing(view) == "theme" }

        let layer = view.backdrop.layer
        XCTAssertFalse(layer === before, "the theme video is drawn on a layer the trailer was never drawn on")
        XCTAssertNil(before?.player, "the trailer's layer has no player")
        XCTAssertNil(before?.superlayer, "and is off the page, so what its player still sends it reaches nothing")
        XCTAssertTrue(layer.superlayer === view.layer, "the new layer is where the one before it was")
        XCTAssertEqual(sized, view.bounds, "as large from the moment it is there: not every page lays it out again")
        XCTAssertEqual(layer.frame, view.bounds, "and as large still")
        XCTAssertEqual(layer.videoGravity, .resizeAspectFill, "filled the same way")

        weak var kept = before
        before = nil
        await until("nothing keeps the trailer's layer") { kept == nil }
    }

    /// The same for a clip that is let go and one that plays there afterwards, however soon it comes: a
    /// title's page and the carousel let one title's clip go and start the next title's. Fails when a
    /// clip plays on the layer the clip let go before it was drawn on.
    func test_aClipThatPlaysAfterOneWasLetGo_isDrawnOnALayerNoClipWasDrawnOn() async throws {
        let view = try await themeVideo(playing: try file("trailer"), asked: Told())
        let before = view.backdrop.layer

        view.setActive(false)   // the title is let go: its picture goes
        await until("its player is let go") { letGo(view) }
        view.setActive(true)
        await until("come back to, the title plays again") { view.backdrop.layer.opacity == 1 }

        XCTAssertFalse(view.backdrop.layer === before, "on a layer the clip before it was never drawn on")
        XCTAssertNil(before.superlayer, "the layer that one was drawn on is off the page")
        XCTAssertTrue(view.backdrop.layer.superlayer === view.layer, "and the new one is in its place")
        XCTAssertEqual(view.backdrop.layer.frame, view.bounds, "as large")
        XCTAssertEqual(view.alpha, 1, "with its picture over the artwork")
    }

    /// A next clip is for the title whose clip is playing: one that arrives once that title was let go
    /// starts nothing, so a late answer plays for nobody. And nil ends the visit on the artwork, as a
    /// clip that failed does: the title is not asked about again until it is come back to.
    func test_aNextClip_isTakenOnlyWhileItsTitlesClipPlays_andNilEndsTheVisitOnTheArtwork() async throws {
        let asked = Told(), trailer = try file("trailer"), theme = try file("theme")
        let idle = ThemeBackdrop(resolve: { _ in nil }, systemAllows: { true }, isForeground: { true })
        XCTAssertFalse(idle.remediaPlay(theme), "with no clip playing there is none to follow")

        let view = try await themeVideo(playing: trailer, asked: asked)
        view.setActive(false)   // the title is let go: its picture goes
        XCTAssertFalse(view.backdrop.remediaPlay(theme), "a title that was let go takes no next clip")
        await until("and its player is let go") { letGo(view) }

        view.setActive(true)
        await until("come back to, the title plays again") { view.backdrop.layer.opacity == 1 }
        XCTAssertTrue(view.backdrop.remediaPlay(nil), "premise: a clip is playing, so its visit can be ended")
        await until("ended, the visit is back on the artwork") { letGo(view) }
        try await Task.sleep(for: .milliseconds(450))   // longer than the theme player's own look, every 300 ms
        XCTAssertTrue(letGo(view), "and stays there")
        XCTAssertEqual(asked.asked.count, 2, "the title is not asked about again in this visit")
    }

    // MARK: - Sound

    /// A clip's sound can be switched on and off again, and clips are always muted by default.
    /// Every clip starts muted, as it always did. A host that has switched sound on
    /// (a top picture's preview, and nobody else) says so to the theme player, which then starts the
    /// next clip with its sound. Saying so does not touch the clip that plays: a press does that, in
    /// the preview, so a reset can leave a clip its sound while its picture goes. Pins the marked line
    /// in `ThemeBackdrop.play`. Fails when a clip starts with sound unasked, when the flag is not read
    /// where a player is made, or when setting it changes the clip that plays.
    func test_aClip_startsMuted_unlessItsHostSaysSoundIsOn_andTheSayingAloneLeavesTheClipThatPlays() async throws {
        let view = try await themeVideo(playing: try file("first", silent: true), asked: Told())
        let first = try XCTUnwrap(view.backdrop.layer.player)
        XCTAssertTrue(first.isMuted, "a clip starts muted")

        view.backdrop.remediaSound = true
        XCTAssertTrue(first.isMuted, "the flag alone does not touch the clip that plays")

        XCTAssertTrue(view.backdrop.remediaPlay(try file("second", silent: true)), "premise: a clip is playing, so its next one is taken")
        await until("the next clip plays") { playing(view) == "second" }
        XCTAssertEqual(view.backdrop.layer.player?.isMuted, false, "a clip that starts while sound is on has sound")
    }

    /// A press of the top picture's sound button gives the clip that plays its sound at once, and
    /// the same press takes it away again. Fails when a press waits for the next clip, or when a
    /// second press leaves sound on.
    func test_aPress_givesTheClipThatPlaysItsSound_atOnce_andASecondPressMutesIt() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer)], silent: true)
        await until("premise: a clip's picture shows") { told.held == [true] }
        let player = try XCTUnwrap(hero.view.backdrop.layer.player)
        XCTAssertTrue(player.isMuted, "premise: a clip starts muted")
        XCTAssertFalse(hero.sound, "premise: sound starts off")

        hero.soundPressed()
        XCTAssertTrue(hero.sound, "a press switches sound on")
        XCTAssertFalse(player.isMuted, "at once, on the clip that plays")

        hero.soundPressed()
        XCTAssertFalse(hero.sound, "the same press switches it back")
        XCTAssertTrue(player.isMuted, "and mutes the clip that plays")
    }

    /// Once it is switched on, sound stays on until the viewer moves away:
    /// it stays on for the title's next clip, and for the next title's clips as the top picture moves
    /// on. Fails when a clip after the one that was switched on starts muted again.
    func test_soundSwitchedOn_staysOnForTheTitlesNextClip_andForTheNextTitlesClips() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)], silent: true)
        await until("premise: the trailer plays") { playing(hero.view) == "trailer" }
        hero.soundPressed()

        await until("the theme video follows") { playing(hero.view) == "theme" }
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, false, "the title's next clip has its sound")

        await until("the title's clips are over, and the page is told to move on") { told.movedOn == 1 }
        XCTAssertTrue(hero.sound, "sound is still on as the page moves on")
        hero.view.backdrop.item = MediaItemRef(providerID: ref.providerID, itemID: "next title")   // as the page's next title does
        await until("the next title's trailer plays") { told.asked.count == 2 && playing(hero.view) == "trailer" }
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, false, "and so have the next title's clips")
    }

    /// Moving away: focus leaving the top picture (down to a row, into the side menu, into a
    /// title's page) switches sound back off, so the app never makes sound by itself later. The clip
    /// that is on its way out is not cut: its sound goes with its picture. Fails when sound stays on
    /// after focus has left, when the leaving clip is muted in mid-sound, or when the title starts over
    /// with sound.
    func test_focusLeavingTheTopPicture_switchesSoundBackOff_andTheTitleStartsOverMuted() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer)], silent: true)
        await until("premise: the trailer's picture shows") { told.held == [true] }
        hero.soundPressed()
        let leaving = try XCTUnwrap(hero.view.backdrop.layer.player)
        XCTAssertFalse(leaving.isMuted, "premise: the clip has its sound")

        hero.focused = false
        XCTAssertFalse(hero.sound, "moving away switches it back")
        XCTAssertFalse(leaving.isMuted, "the clip on its way out keeps its sound while its picture goes")

        await until("premise: the clip is let go") { letGo(hero.view) }
        hero.focused = true
        await until("focus coming back starts the title over") { playing(hero.view) == "trailer" }
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, true, "muted, as every visit starts")
    }

    /// Sound goes back off when the app is left too (the Home button, the screensaver, Siri or Control
    /// Center over the app), so coming back never starts with sound. A preview on a center of the
    /// test's own: nothing here leaves the test app. Fails when the preview no longer follows the app
    /// being left.
    func test_theAppBeingLeft_switchesSoundBackOff() async {
        let center = NotificationCenter(), hero = RemediaHeroPreview(center: center)
        hero.soundPressed()
        XCTAssertTrue(hero.sound, "premise: sound is on")

        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        await until("sound is back off") { !hero.sound }
    }

    /// A press that comes while no clip is on the layer (between two titles, while the next one is
    /// rested on) holds for the clip that comes. Fails when a press only switches the clip that plays.
    func test_aPressWhileNoClipIsOnTheLayer_holdsForTheClipThatComes() async throws {
        let (hero, _) = try preview(of: [clip("trailer", .trailer)], rest: .milliseconds(300), silent: true)
        XCTAssertNil(hero.view.backdrop.layer.player, "premise: nothing plays yet")

        hero.soundPressed()
        await until("the clip plays") { playing(hero.view) == "trailer" }
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, false, "the clip that comes has its sound")
    }

    /// A clip that has its sound keeps it while its picture goes (a press alone touches the clip that
    /// plays), so the sound has to go as the picture does: in steps, in the dissolve's own time
    /// (`RemediaMotion.settle`), silent before the clip is let go. Pins the steps in `leave(then:)` of
    /// `RemediaThemeFade`. Fails when a leaving clip is at full volume until it is cut, when its sound
    /// goes in one step, or when the clip that follows starts quieter than a clip does.
    func test_aClipsSound_stepsDownWithItsPicture_asItGivesWayToItsTitlesNextClip() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "with Reduce Motion a picture has no dissolve")
        let (hero, _) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)], silent: true)
        await until("premise: the trailer shows") { playing(hero.view) == "trailer" && hero.view.backdrop.layer.opacity == 1 }
        let leaving = try XCTUnwrap(hero.view.backdrop.layer.player)
        hero.soundPressed()
        var heard: [Float] = [leaving.volume]
        XCTAssertEqual(heard, [1], "premise: a clip plays at full volume")

        await until("the theme video follows") {
            if heard.last != leaving.volume { heard.append(leaving.volume) }
            return playing(hero.view) == "theme"
        }
        // Waited for, not read at once: a step that the Mac ran late lands a moment after the clip is let
        // go, where nobody hears it (a clip that is let go is paused).
        await until("silent by the time it was let go") { leaving.volume == 0 }
        XCTAssertGreaterThan(heard.count, 3, "in steps, with its picture: \(heard)")
        XCTAssertEqual(heard, heard.sorted(by: >), "never louder again")
        XCTAssertEqual(hero.view.backdrop.layer.player?.volume, 1, "the clip that follows starts at full volume")
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, false, "with its sound")
    }

    /// A clip nobody can see has no dissolve to wait for, so it is cut with its picture, and nothing is
    /// left stepping a volume: the steps start only where the dissolve does. A guard, which passes
    /// without the steps too: it fails when a clip let go at once goes on playing, when sound stays on,
    /// or when its volume is stepped though it had no dissolve.
    func test_aClipLetGoWithNoDissolve_isCutWithItsPicture_andNothingStepsItsSound() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer)], silent: true)
        await until("premise: the trailer's picture shows") { told.held == [true] }
        hero.soundPressed()
        let leaving = try XCTUnwrap(hero.view.backdrop.layer.player)
        XCTAssertFalse(leaving.isMuted, "premise: the clip has its sound")

        hero.view.removeFromSuperview()   // off its page, so nobody can see it
        hero.focused = false
        XCTAssertTrue(letGo(hero.view), "nobody can see it: let go at once")
        XCTAssertFalse(hero.sound, "and sound is back off")
        XCTAssertEqual(leaving.rate, 0, "it plays no more")
        try await Task.sleep(for: .milliseconds(450))   // longer than the dissolve it did not have
        XCTAssertEqual(leaving.volume, 1, "and nothing stepped its sound down")
    }

    // MARK: - The sound button

    /// A page that sends focus where it is told.
    private final class FocusHost: UIViewController {
        var wanted: UIView?
        override var preferredFocusEnvironments: [UIFocusEnvironment] { wanted.map { [$0] } ?? super.preferredFocusEnvironments }
    }

    /// Puts a row of buttons on `page`, where a top picture's row stands.
    private func place(_ row: UIView, on page: UIViewController) {
        page.view.addSubview(row)
        NSLayoutConstraint.activate([row.leadingAnchor.constraint(equalTo: page.view.leadingAnchor, constant: 80),
                                     row.topAnchor.constraint(equalTo: page.view.topAnchor, constant: 400),
                                     row.widthAnchor.constraint(equalToConstant: 900)])
        page.view.layoutIfNeeded()
    }

    /// `row` on the page of a key window, with focus on `target`: tvOS's own focus, which a view's
    /// `isFocused` and a row's focus requests go by. The app's own window takes key back now and
    /// then, a moment after this one took it, so key is taken again until focus is where it should be.
    /// A row of buttons is placed where a top picture's stands; a view with a frame of its own (a top
    /// picture's cell) goes on the page as it is. Hands back the window that was key before, which is
    /// the app's own, for a test that gives key back to it.
    @discardableResult
    private func key(holding row: UIView, focusOn target: UIView) async throws -> UIWindow? {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene), page = FocusHost()
        window.rootViewController = page
        if row.translatesAutoresizingMaskIntoConstraints { page.view.addSubview(row) } else { place(row, on: page) }
        page.wanted = target
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true; appWindow?.makeKey() }
        for _ in 0..<150 where !target.isFocused {
            if !window.isKeyWindow { window.makeKey() }
            page.setNeedsFocusUpdate()
            page.updateFocusIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        page.wanted = nil
        return appWindow
    }

    /// What the sound button's glyph is: the description of a symbol's image names the symbol.
    private func glyph(_ row: HeroButtonRowView) throws -> String {
        func images(_ view: UIView) -> [UIImage] { view.subviews.flatMap { [($0 as? UIImageView)?.image].compactMap { $0 } + images($0) } }
        return String(describing: try XCTUnwrap(images(row.soundButton).first, "the button shows a glyph"))
    }

    /// The row's order is Play, Info, Sound, Next, and with no clip there is no button. Pins two of the lines
    /// marked "Remedia:" in `HeroButtonRowView.init`: the button in the stack, and hidden at first.
    func test_theSoundButton_standsBetweenInfoAndNext_andIsNotThereUntilItIsHanded() throws {
        let row = HeroButtonRowView()
        let stack = try XCTUnwrap(row.soundButton.superview as? UIStackView, "the sound button is one of the row's buttons")
        XCTAssertTrue(stack.arrangedSubviews.elementsEqual([row.playButton, row.infoButton, row.soundButton, row.nextButton], by: ===),
                      "Play, Info, Sound, Next")
        XCTAssertTrue(row.soundButton.isHidden, "no clip, no button")
    }

    /// The button says whether sound is on, in its glyph and to VoiceOver, and goes when it is handed
    /// nothing. One handed over again while it is going stays: the going that was under way does not
    /// hide it afterwards. On a page on screen, so the going takes its time, as in the app.
    func test_theSoundButton_saysItsState_inItsGlyph_andToVoiceOver() async throws {
        let row = HeroButtonRowView()
        place(row, on: try page())
        row.remediaSound(false)
        XCTAssertFalse(row.soundButton.isHidden, "handed a state, it is there")
        XCTAssertEqual(row.soundButton.alpha, 1)
        XCTAssertEqual(row.soundButton.accessibilityLabel, "Sound")
        XCTAssertEqual(row.soundButton.accessibilityValue, "Off")
        let off = try glyph(row)
        XCTAssertTrue(off.contains("speaker.slash.fill"), "a crossed-out speaker while sound is off: \(off)")

        row.remediaSound(true)
        XCTAssertEqual(row.soundButton.accessibilityValue, "On")
        let on = try glyph(row)
        XCTAssertTrue(on.contains("speaker.wave.2.fill"), "a speaker with waves while sound is on: \(on)")

        row.remediaSound(nil)
        XCTAssertFalse(row.soundButton.isHidden, "it fades first")
        await until("it goes") { row.soundButton.isHidden }

        row.remediaSound(true)
        row.remediaSound(nil)
        row.remediaSound(false)   // handed over again while it was going
        try await Task.sleep(for: .milliseconds(500))   // longer than the going takes
        XCTAssertFalse(row.soundButton.isHidden, "the going that was under way does not hide it afterwards")
        XCTAssertEqual(row.soundButton.alpha, 1)
        XCTAssertTrue(row.soundButton.isUserInteractionEnabled, "and it takes a press again")
        XCTAssertEqual(row.soundButton.accessibilityValue, "Off", "saying what it was handed last")
    }

    /// The button takes focus only while focus is inside the top picture, as Info and Next do, so
    /// a move up from the rows can only land on Play. Pins the line marked "Remedia:" in
    /// `HeroButtonRowView.setSecondaryButtonsFocusable`.
    func test_theSoundButton_takesFocusOnlyWhileFocusIsInTheTopPicture_asInfoAndNextDo() {
        let row = HeroButtonRowView()
        row.remediaSound(false)
        row.setSecondaryButtonsFocusable(false)
        XCTAssertFalse(row.soundButton.canBecomeFocused, "focus is not in the top picture")
        row.setSecondaryButtonsFocusable(true)
        XCTAssertTrue(row.soundButton.canBecomeFocused, "focus is in the top picture")
    }

    /// A row told to let its button go while the button holds focus hands focus to Play. The preview
    /// tells no button in focus to go (`test_theSoundButton_neverGoesWhileItHoldsFocus…`), so this is
    /// for a top picture the preview has let go of with focus on its button (`RemediaHeroPreview.bind`).
    /// With tvOS's own focus, in a key window. The top picture sets the
    /// button's focus flag again at every focus move inside it, so what keeps a going button out of
    /// focus is that it takes no input: tvOS passes over such a view. Left to tvOS, focus does reach
    /// Play (seen in this test before the row handed focus over itself), but not in the same turn,
    /// and how much later was not measured: until then the button would hold focus and take no
    /// press. So the row hands focus over as it goes.
    func test_theSoundButton_goingWhileItHoldsFocus_handsFocusToPlay() async throws {
        let row = HeroButtonRowView()
        row.setSecondaryButtonsFocusable(true)
        row.remediaSound(false)
        try await key(holding: row, focusOn: row.soundButton)
        XCTAssertTrue(row.soundButton.isFocused, "premise: the sound button holds focus")

        row.remediaSound(nil)
        XCTAssertTrue(row.playButton.isFocused, "focus is on Play at once, before the button has faded")
        XCTAssertFalse(row.soundButton.isFocused, "and not on a button that is going")
        XCTAssertFalse(row.soundButton.isUserInteractionEnabled, "a button that is going takes no focus and no press")
        await until("the button has gone") { row.soundButton.isHidden }
        XCTAssertTrue(row.playButton.isFocused, "with focus still on Play")
    }

    /// The preview gives the button its press each time it is tied to a top picture, and a row is
    /// handed on from one preview's visit to the next: only the handler given last may run.
    func test_aPressOfTheSoundButton_runsTheHandlerItWasGivenLast() {
        let row = HeroButtonRowView(), ran = Told()
        row.remediaSoundPressed { ran.asked.append("first") }
        row.remediaSoundPressed { ran.asked.append("second") }
        row.soundButton.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(ran.asked, ["second"], "one press, and the handler given last ran, alone")
    }

    // MARK: - The top picture hands its button to the preview

    /// A top picture's cell of two films, as Home's page configures one.
    private func topPictureCell() -> HeroOverlayCell {
        let cell = HeroOverlayCell(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        cell.configure(withMediaItems: .init(items: [film("first"), film("second")], initialIndex: 0,
                                             onIndexChanged: { _, _, _ in }, onPlay: { _ in }, onInfo: { _ in }))
        return cell
    }

    /// Says to a top picture that focus came to its Play, or left it for somewhere else, as tvOS does.
    private func say(focus: Bool, to top: HeroOverlayView) {
        let play = top.remediaButtons.playButton, elsewhere = UIView()
        top.didUpdateFocus(in: FocusMove.make(from: focus ? elsewhere : play, to: focus ? play : elsewhere),
                           with: UIFocusAnimationCoordinator())
    }

    /// A clip's sound is switched on and off by a button of the top picture's row, and every clip
    /// starts muted. The preview is what hands the button over: there while a title's clips hold
    /// the page, saying Off until it is pressed, and its press is the preview's. With sound on the
    /// button stays when the clips are over, so focus can stay on it as the page moves on to its
    /// next title (sound stays on until the viewer moves away), and goes once focus has left.
    /// Pins the two members marked "Remedia:" in `HeroOverlayView.swift`. Fails when the preview hands
    /// the top picture no button, when a press of it does nothing, or when a button that says On goes
    /// with the title's clips.
    func test_theTopPicture_offersTheSoundButton_whileATitlesClipsHoldThePage_andItsPressSwitchesSound() async throws {
        let (hero, _) = try preview(of: [clip("trailer", .trailer)], silent: true)
        let cell = topPictureCell(), top = cell.overlay, button = top.remediaButtons.soundButton
        try page().view.addSubview(cell)
        say(focus: true, to: top)
        XCTAssertTrue(button.isHidden, "premise: no clip, no button")
        hero.bind(to: top)

        await until("a clip's picture shows") { top.remediaPreviewHolds }
        XCTAssertFalse(button.isHidden, "the button is there while a clip holds the page")
        XCTAssertEqual(button.accessibilityValue, "Off", "and says that sound is off")

        button.sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(hero.sound, "its press switches sound on")
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, false, "on the clip that plays")
        XCTAssertEqual(button.accessibilityValue, "On", "and the button says so")

        await until("the title's clips are over") { !top.remediaPreviewHolds }
        try await Task.sleep(for: .milliseconds(500))   // longer than a button takes to go
        XCTAssertFalse(button.isHidden, "with sound on it stays, so focus can stay on it as the page moves on")
        XCTAssertEqual(button.alpha, 1)
        XCTAssertEqual(button.accessibilityValue, "On", "still saying that sound is on")

        say(focus: false, to: top)
        XCTAssertFalse(hero.sound, "focus leaving switches sound back off")
        await until("and the button goes") { button.isHidden }
    }

    /// With no clip there is no button. With sound off the button goes when the title's clips are over,
    /// unless it holds focus (the test after this one): a top picture with nothing playing offers
    /// nothing to switch. Fails when the button outstays the clips, or is never there.
    func test_withSoundOff_theSoundButtonGoes_whenTheTitlesClipsAreOver() async throws {
        let (hero, _) = try preview(of: [clip("trailer", .trailer)])
        let cell = topPictureCell(), top = cell.overlay, button = top.remediaButtons.soundButton
        try page().view.addSubview(cell)
        say(focus: true, to: top)
        hero.bind(to: top)
        await until("a clip's picture shows, and the button is there") { top.remediaPreviewHolds && !button.isHidden }

        await until("the title's clips are over") { !top.remediaPreviewHolds }
        await until("and the button goes with them") { button.isHidden }
        XCTAssertFalse(hero.sound, "sound was never on")
    }

    /// Moves tvOS's own focus to `target`, on the page `key(holding:focusOn:)` made.
    private func focus(_ target: UIView) async throws {
        let page = try XCTUnwrap(target.window?.rootViewController as? FocusHost, "the view is on a page of key(holding:focusOn:)")
        page.wanted = target
        for _ in 0..<150 where !target.isFocused {
            if target.window?.isKeyWindow == false { target.window?.makeKey() }
            page.setNeedsFocusUpdate()
            page.updateFocusIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        page.wanted = nil
    }

    /// Found in a walk with the remote (2026-11-19). With sound on the page had moved on to its next
    /// title, and in the seconds before that title's clip a press switched sound off: the button went
    /// from under the press, focus went to Play, and the next press played the film. So the button never
    /// goes while it holds focus: not when the title's clips are over with sound off, and not at a press
    /// of its own. It goes once focus is off it and nothing keeps it. With tvOS's own focus, in a key
    /// window. Fails when a button in focus goes with the title's clips, when a press that switches
    /// sound off between two titles takes it away, or when it stays after focus has moved to Play.
    func test_theSoundButton_neverGoesWhileItHoldsFocus_andGoesOnceFocusIsOffIt() async throws {
        let (hero, _) = try preview(of: [clip("trailer", .trailer)], silent: true)
        let cell = topPictureCell(), top = cell.overlay, row = top.remediaButtons, button = row.soundButton
        try await key(holding: cell, focusOn: row.playButton)
        hero.bind(to: top)
        await until("a clip's picture shows, and the button is there") { top.remediaPreviewHolds && !button.isHidden }
        try await focus(button)
        XCTAssertTrue(button.isFocused, "premise: tvOS's focus is on the sound button")
        XCTAssertFalse(hero.sound, "premise: sound is off")

        await until("the title's clips are over") { !top.remediaPreviewHolds }
        try await Task.sleep(for: .milliseconds(500))   // longer than a button takes to go
        XCTAssertTrue(button.isFocused, "the clips over, focus is still on the button")
        XCTAssertFalse(button.isHidden, "which stays, though nothing plays and sound is off")
        XCTAssertEqual(button.alpha, 1)

        button.sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(hero.sound, "premise: between two titles a press switches sound on")
        button.sendActions(for: .primaryActionTriggered)
        XCTAssertFalse(hero.sound, "and the next press switches it off again")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(button.isFocused, "that press does not take the button away: focus is still on it")
        XCTAssertFalse(button.isHidden)
        XCTAssertEqual(button.alpha, 1)
        XCTAssertTrue(button.isUserInteractionEnabled, "so the next press is the button's again, not Play's")
        XCTAssertEqual(button.accessibilityValue, "Off", "and it says that sound is off")

        try await focus(row.playButton)
        XCTAssertTrue(row.playButton.isFocused, "premise: focus has moved to Play")
        await until("with focus off it, nothing playing and sound off, the button goes") { button.isHidden }
        XCTAssertTrue(row.playButton.isFocused, "and focus stays on Play")
    }

    /// The page hands the preview its top picture each time it draws that cell, and can hand it another
    /// cell's while sound is on. Focus is on the one handed over last, so sound stays on and that one's
    /// button says so; the one before has no button, and a press of it has no say any more. Fails when
    /// a top picture handed over anew shows no button until the next change, when the one before keeps
    /// its button, or when the one before can still switch sound.
    func test_thePreviewTiedToAnotherTopPicture_withSoundOn_showsItThere_andTheOneBeforeHasNoButton() async {
        let hero = RemediaHeroPreview()
        let first = HeroOverlayView(), second = HeroOverlayView()
        say(focus: true, to: first)
        say(focus: true, to: second)
        hero.bind(to: first)
        hero.soundPressed()
        XCTAssertTrue(hero.sound, "premise: sound is on")
        XCTAssertFalse(first.remediaButtons.soundButton.isHidden, "premise: with sound on, the top picture has its button")
        XCTAssertEqual(first.remediaButtons.soundButton.accessibilityValue, "On", "premise: which says so")

        hero.bind(to: second)
        XCTAssertTrue(hero.sound, "focus is on the one handed over last, so sound stays on")
        XCTAssertFalse(second.remediaButtons.soundButton.isHidden, "and that one has the button")
        XCTAssertEqual(second.remediaButtons.soundButton.accessibilityValue, "On", "saying that sound is on")
        await until("the one before has no button") { first.remediaButtons.soundButton.isHidden }

        first.remediaButtons.soundButton.sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(hero.sound, "and its button has no say any more")
        second.remediaButtons.soundButton.sendActions(for: .primaryActionTriggered)
        XCTAssertFalse(hero.sound, "the press that counts is the one handed over last's")
    }

    /// Sound stays on only until the viewer moves away, and that has to hold when focus goes to
    /// another window with sound on: Who's Watching, which a held Play/Pause opens, is a window of
    /// its own over the app's. A learning test, with tvOS's own focus: it shows whether tvOS tells
    /// a view that focus has gone to another window. The app's own window, which a test's key
    /// window stands over, takes key here as Who's Watching's does there.
    func test_focusGoingToAnotherWindow_isSaidToTheTopPicture_soSoundGoesBackOff() async throws {
        let cell = topPictureCell(), top = cell.overlay
        let appWindow = try await key(holding: cell, focusOn: top.remediaButtons.playButton)
        let other = try XCTUnwrap(appWindow, "premise: the app has a window of its own")
        let hero = RemediaHeroPreview()
        hero.bind(to: top)
        hero.soundPressed()
        XCTAssertTrue(top.remediaButtons.playButton.isFocused, "premise: tvOS's focus is on the top picture's Play")
        XCTAssertTrue(hero.focused, "premise: and the preview knows it")
        XCTAssertTrue(hero.sound, "premise: sound is on")

        other.makeKey()
        UIFocusSystem.focusSystem(for: other)?.updateFocusIfNeeded()
        await until("the top picture is told that focus has gone") { !hero.focused }
        XCTAssertFalse(hero.sound, "and sound is back off")
    }
}

// MARK: - The two switches

extension RemediaHeroPreviewTests {
    /// Puts both switches back as the app comes, after the test.
    private func switchesBack() {
        addTeardownBlock { @MainActor in
            UserDefaults.standard.removeObject(forKey: RemediaTeasers.heroRotationKey)
            UserDefaults.standard.removeObject(forKey: RemediaTeasers.backdropKey)
        }
    }

    /// A title's teasers in the top picture's rotation can be switched on and off in Appearance
    /// settings, and so can the teasers behind a title's own page, each by a switch of its own,
    /// both on unless switched off. Fails when a switch starts off, when one moves the other, or
    /// when either is kept under another key (a sent log's settings carry these two names).
    func test_bothTeaserSwitches_areOn_untilSwitchedOff_andAreKeptUnderTheirOwnKeys() {
        switchesBack()
        UserDefaults.standard.removeObject(forKey: RemediaTeasers.heroRotationKey)
        UserDefaults.standard.removeObject(forKey: RemediaTeasers.backdropKey)

        XCTAssertEqual(RemediaTeasers.heroRotationKey, "remediaHeroRotationTeasers")
        XCTAssertEqual(RemediaTeasers.backdropKey, "remediaBackdropTeasers")
        XCTAssertTrue(RemediaTeasers.inHeroRotation, "on as the app comes")
        XCTAssertTrue(RemediaTeasers.inBackdrop, "on as the app comes")

        RemediaTeasers.inHeroRotation = false
        XCTAssertFalse(RemediaTeasers.inHeroRotation)
        XCTAssertTrue(RemediaTeasers.inBackdrop, "each is its own")
        XCTAssertEqual(UserDefaults.standard.object(forKey: "remediaHeroRotationTeasers") as? Bool, false)
        RemediaTeasers.inBackdrop = false
        XCTAssertFalse(RemediaTeasers.inBackdrop)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "remediaBackdropTeasers") as? Bool, false)
        RemediaTeasers.inHeroRotation = true
        XCTAssertTrue(RemediaTeasers.inHeroRotation)
        XCTAssertFalse(RemediaTeasers.inBackdrop, "each is its own")
    }

    /// Hero Rotation off: a top picture plays no clip and asks its server for none, so no clip keeps
    /// the page and it moves on by its own timer. Fails when the switch is not read where the theme
    /// player asks whether a clip may play.
    func test_withHeroRotationOff_aTopPictureAsksForNoClip_playsNone_andKeepsNoPage() async throws {
        switchesBack()
        RemediaTeasers.inHeroRotation = false
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)])

        try await Task.sleep(for: .milliseconds(900))   // three looks of the theme player

        XCTAssertEqual(told.asked, [], "the server is asked for no clip")
        XCTAssertTrue(letGo(hero.view), "and none plays")
        XCTAssertEqual(told.held, [], "so no clip keeps the page")
        XCTAssertEqual(told.movedOn, 0)
    }

    /// The switch is read each time the theme player looks, about three times a second: switched off,
    /// a clip that plays is let go, and switched on again the title starts over. Settings is another
    /// page, so in the app the switch has been read by the time a top picture is back on screen.
    func test_heroRotationSwitchedOffWhileAClipPlays_letsItGo_andSwitchedOnAgainTheTitleStartsOver() async throws {
        switchesBack()
        let (hero, told) = try preview(of: [clip("trailer", .trailer)])
        await until("the trailer plays") { playing(hero.view) == "trailer" }

        RemediaTeasers.inHeroRotation = false
        await until("switched off, the clip is let go") { letGo(hero.view) }
        XCTAssertEqual(told.movedOn, 0, "let go by the switch, and not because it had played to its end")
        let askedByThen = told.asked.count

        RemediaTeasers.inHeroRotation = true
        await until("switched on, the title is asked for its clips again") { told.asked.count == askedByThen + 1 }
        await until("and its trailer plays") { playing(hero.view) == "trailer" }
    }

    /// Each switch is its own: the Backdrop switch is a title's own page's, and a top picture does not read it.
    func test_theBackdropSwitch_isNotATopPictures() async throws {
        switchesBack()
        RemediaTeasers.inBackdrop = false
        let (hero, _) = try preview(of: [clip("trailer", .trailer)])

        await until("a top picture plays whatever the Backdrop switch says") { playing(hero.view) == "trailer" }
    }

    /// Backdrop off: a theme-video view that makes its own player, which a season's page and an
    /// episode's do, asks its server for no theme video. Switched on, it asks. The server here is a
    /// stand-in that has no theme video for the title, so nothing plays either way: what the test
    /// reads is whether the title's server was asked. Fails when the player that view makes for
    /// itself does not read the switch.
    func test_withBackdropOff_aThemeVideoViewOfItsOwn_asksForNoThemeVideo_andSwitchedOnItAsks() async throws {
        switchesBack()
        let was = (HostPlatform.isForeground, HostPlatform.allowsVideoPreviews)
        (HostPlatform.isForeground, HostPlatform.allowsVideoPreviews) = ({ true }, { true })
        let jellyfin = provider()
        XCTAssertEqual(jellyfin.id, ref.providerID, "premise: the title is this server's")
        MediaProviderRegistry.shared.register(jellyfin)
        addTeardownBlock { @MainActor in
            (HostPlatform.isForeground, HostPlatform.allowsVideoPreviews) = was
            MediaProviderRegistry.shared.unregister(providerID: jellyfin.id)
        }
        server.respond("/Items/film/ThemeVideos", body: #"{"Items":[]}"#)
        RemediaTeasers.inBackdrop = false

        let view = ThemeVideoBackdropView()
        let host = try page()
        view.frame = CGRect(x: 0, y: 0, width: 640, height: 360)
        host.view.addSubview(view)
        view.configure(item: ref, host: host)
        view.setActive(true)
        addTeardownBlock { @MainActor in view.setActive(false) }

        try await Task.sleep(for: .milliseconds(900))   // three looks of the theme player
        XCTAssertFalse(asked("/ThemeVideos"), "with Backdrop off the server is asked for no theme video")

        RemediaTeasers.inBackdrop = true
        await until("switched on, the title's theme video is asked for") { asked("/ThemeVideos") }
    }

    // MARK: The rows in Settings

    /// As a sign-in to a Jellyfin server, put back after the test.
    private func signedInToJellyfin() throws {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "teasers-test",
                                              serverName: "Den", userID: "u1", userName: "scott")
        let was = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            if let was { UserDefaults.standard.set(was, forKey: JellyfinSession.accountKey) }
            else { UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey) }
        }
    }

    /// Settings, Appearance has a group of its own, "Teasers", with a switch for each place, the
    /// top picture's rotation and behind a title's own page. It stands after the page's
    /// first group and before Home's. Each switch is on, and sets its own place and not the other.
    func test_settingsAppearance_hasATeasersGroup_withASwitchForEachPlace_bothOn() throws {
        switchesBack()
        try signedInToJellyfin()

        let rows = SettingsContent.remediaRows(for: .appearance)

        let hero = try XCTUnwrap(rows.firstIndex { $0.id == "teasersHeroRotation" }, "Appearance lists the row: \(rows.map(\.id))")
        XCTAssertTrue(rows[hero - 1].isHeader, "under a caption of its own")
        XCTAssertEqual(rows[hero - 1].title, "Teasers")
        XCTAssertEqual(rows[hero - 2].id, "skipPreview", "after the page's first group: \(rows.map(\.id))")
        XCTAssertEqual(rows[hero].title, "Hero Rotation")
        XCTAssertEqual(rows[hero + 1].id, "teasersBackdrop")
        XCTAssertEqual(rows[hero + 1].title, "Backdrop")
        XCTAssertTrue(rows[hero + 2].isHeader, "and Home's group follows: \(rows.map(\.id))")
        guard case .toggle(let heroIsOn, let setHero, _) = rows[hero].kind,
              case .toggle(let backdropIsOn, let setBackdrop, _) = rows[hero + 1].kind else { return XCTFail("two switches") }
        XCTAssertTrue(heroIsOn(), "on as the app comes")
        XCTAssertTrue(backdropIsOn(), "on as the app comes")

        setHero(false)
        XCTAssertFalse(heroIsOn())
        XCTAssertFalse(RemediaTeasers.inHeroRotation, "the row sets what a top picture reads")
        XCTAssertTrue(RemediaTeasers.inBackdrop, "and not the other place")
        setBackdrop(false)
        XCTAssertFalse(backdropIsOn())
        XCTAssertFalse(RemediaTeasers.inBackdrop, "the row sets what a title's page reads")
        setHero(true)
        XCTAssertTrue(RemediaTeasers.inHeroRotation)
        XCTAssertFalse(RemediaTeasers.inBackdrop, "and not the other place")
    }

    /// A title's clips are its Jellyfin server's: with none signed in the rows would set nothing.
    func test_withNoJellyfinServer_settingsHasNoTeasersGroup() throws {
        let was = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in if let was { UserDefaults.standard.set(was, forKey: JellyfinSession.accountKey) } }

        let rows = SettingsContent.remediaRows(for: .appearance)

        XCTAssertFalse(rows.contains { $0.id.hasPrefix("teasers") || $0.title == "Teasers" }, "\(rows.map(\.id))")
    }

    /// A row has no subtitle: what it does is said in the left panel, which holds three lines. Each
    /// switch's words are in every language the app carries, and fit there in each.
    func test_eachTeaserSwitch_hasWordsForTheLeftPanel_inEveryLanguage_thatFitIt() throws {
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        for id in ["teasersHeroRotation", "teasersBackdrop"] {
            let english = try XCTUnwrap(SettingsDescriptorStore.descriptor(for: id), "the left panel says what \(id) is").description
            for language in languages {
                // English is the catalog's key: the built app holds no entry for it.
                var text = english
                if language != "en" {
                    let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
                    text = bundle.localizedString(forKey: english, value: "none", table: nil)
                    XCTAssertNotEqual(text, "none", "\(language) has no text for \(id)")
                    XCTAssertNotEqual(text, english, "\(language) shows the English for \(id)")
                }
                let label = UILabel()
                label.font = SettingsLeftPanelView.descriptionFont
                label.numberOfLines = 0
                label.text = text
                let height = label.sizeThatFits(CGSize(width: SettingsLeftPanelView.width, height: .greatestFiniteMagnitude)).height
                XCTAssertLessThanOrEqual(Int((height / label.font.lineHeight).rounded()), SettingsLeftPanelView.descriptionLines, "\(language): \(text)")
            }
        }
    }
}

// MARK: - Behind a title's own page

extension RemediaHeroPreviewTests {
    /// Whether a theme-video view's player moves: its clock read twice, a little apart.
    private func moves(_ view: ThemeVideoBackdropView) async -> Bool {
        let first = view.backdrop.layer.player?.currentTime().seconds ?? .nan
        try? await Task.sleep(for: .milliseconds(300))
        let second = view.backdrop.layer.player?.currentTime().seconds ?? .nan
        return first.isFinite && second.isFinite && first != second
    }

    /// How many rounds of its clip a theme-video view's player holds: one for a clip that plays once,
    /// more for a clip that is left to loop.
    private func rounds(_ view: ThemeVideoBackdropView) -> Int {
        (view.backdrop.layer.player as? AVQueuePlayer)?.items().count ?? 0
    }

    /// A title's clips play behind its own page too, not only in a top picture's rotation: its
    /// trailer once, then each theme video once, then the page's picture. Nothing there goes by
    /// focus on a top picture. The fixture is two seconds long. Fails when a theme video is left
    /// to loop, as it was before, or when a page is told to move on.
    func test_behindATitlesPage_theTrailer_thenEachThemeVideoOnce_thenThePicture() async throws {
        let was = RemediaHeroPreview.shuffled
        addTeardownBlock { @MainActor in RemediaHeroPreview.shuffled = was }
        RemediaHeroPreview.shuffled = { $0 }
        let (hero, told) = try preview(of: [clip("trailer", .trailer), clip("first", .theme), clip("second", .theme)],
                                       focused: false, in: .titlePage)

        await until("the trailer plays first, with no focus on any top picture") { playing(hero.view) == "trailer" }
        await until("then the first theme video") { playing(hero.view) == "first" }
        await until("then the second") { playing(hero.view) == "second" }
        await until("and then the page is back on its picture") { letGo(hero.view) }
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertTrue(letGo(hero.view), "nothing is played again")
        XCTAssertEqual(told.movedOn, 0, "no page is told to move on")
        XCTAssertEqual(told.asked, ["film"], "the title was asked for its clips once")
    }

    /// A title's page asked its server for its theme video as it opened, and asks for its clips the
    /// same way. Only a trailer waits: its three seconds, counted from the page's opening. Fails when
    /// nothing is asked before the rest is over, as in a top picture, or when a trailer starts sooner.
    func test_behindATitlesPage_theServerIsAskedAsThePageOpens_andATrailerWaitsOutTheRest() async throws {
        let opened = ContinuousClock.now
        let (hero, told) = try preview(of: [clip("trailer", .trailer)], rest: .milliseconds(1500), focused: false, in: .titlePage)

        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(told.asked, ["film"], "the server is asked as the page opens")
        XCTAssertTrue(letGo(hero.view), "and the trailer waits")
        await until("the trailer plays once the rest is over") { playing(hero.view) == "trailer" }
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - opened, .milliseconds(1500), "and not sooner")
    }

    /// A title with no trailer: its theme video starts when the page opens, with no rest waited out,
    /// plays once, and the page is back on its picture. Fails when such a title waits out a trailer's
    /// rest (half a minute here).
    func test_behindATitlesPage_aTitleWithNoTrailer_playsAThemeVideoAtOnce_thenThePicture() async throws {
        let (hero, _) = try preview(of: [clip("theme", .theme)], rest: .seconds(30), focused: false, in: .titlePage)

        await until("its theme video plays, with no rest waited out") { playing(hero.view) == "theme" }
        await until("once, and then the page is back on its picture") { letGo(hero.view) }
    }

    /// A title with a trailer and no theme video: the trailer once, and the page is back on its picture.
    func test_behindATitlesPage_aTrailerAlone_playsOnce_andThePageIsBackOnItsPicture() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer)], focused: false, in: .titlePage)

        await until("the trailer plays") { playing(hero.view) == "trailer" }
        await until("and once it has played, the page is back on its picture") { letGo(hero.view) }
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertTrue(letGo(hero.view), "the trailer is not played again")
        XCTAssertEqual(told.asked, ["film"], "and the server is not asked again")
    }

    /// The 45 seconds hold behind a title's page too: a trailer longer than the cut gives way there.
    func test_behindATitlesPage_aTrailerLongerThanTheCut_givesWayThere() async throws {
        let (hero, _) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)], cut: 1, focused: false, in: .titlePage)
        var reached: [String: Double] = [:]   // how far into itself each clip was seen to play
        func watch() {
            guard let name = playing(hero.view), let time = hero.view.backdrop.layer.player?.currentTime().seconds,
                  time.isFinite else { return }
            reached[name] = max(reached[name] ?? 0, time)
        }

        await until("the trailer, then the theme video") { watch(); return reached["theme"] != nil }

        let trailer = try XCTUnwrap(reached["trailer"], "the trailer played")
        // Cut, it is let go about 0.9 s in; not cut, it would play past 1.7 s.
        XCTAssertLessThan(trailer, 1.3, "a trailer of two seconds, cut at one, is gone long before its end")
    }

    /// A trailer its server would have to convert is passed over, and then nothing waits: the theme
    /// video starts as it would for a title with no trailer.
    func test_behindATitlesPage_aTrailerItsServerCannotPlay_isPassedOver_andTheThemeVideoStartsAtOnce() async throws {
        let (hero, _) = try preview(of: [clip("mkv-trailer", .trailer), clip("theme", .theme)], rest: .seconds(30),
                                    focused: false, in: .titlePage)

        await until("the theme video plays, with no rest waited out for a trailer that cannot play") { playing(hero.view) == "theme" }
    }

    /// Which theme video follows is picked for the visit, as it was before a title's page had trailers
    /// (the inherited lookup picks one at random). Here the picking is handed in, so the test can say
    /// which. Fails when a title's page always plays the theme video its server lists first.
    func test_behindATitlesPage_theThemeVideoIsPickedForTheVisit_notAlwaysTheServersFirst() async throws {
        let was = RemediaHeroPreview.shuffled
        addTeardownBlock { @MainActor in RemediaHeroPreview.shuffled = was }
        RemediaHeroPreview.shuffled = { $0.reversed() }
        let (hero, _) = try preview(of: [clip("first", .theme), clip("second", .theme)], focused: false, in: .titlePage)

        await until("the theme video the picking put first") { playing(hero.view) == "second" }
    }

    /// A page left while its trailer waits plays nothing later, and coming back starts the visit
    /// over: the server is asked again, and the trailer waits out a whole rest.
    func test_behindATitlesPage_leftDuringTheRest_nothingPlaysLater_andBackOnItTheVisitStartsOver() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer)], rest: .milliseconds(800), focused: false, in: .titlePage)

        try await Task.sleep(for: .milliseconds(300))
        hero.view.setActive(false)   // as the page closing, a page over it, or the app being left does
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertTrue(letGo(hero.view), "a page left during the rest plays nothing later")

        let back = ContinuousClock.now
        hero.view.setActive(true)
        await until("back on the page, its trailer plays") { playing(hero.view) == "trailer" }
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - back, .milliseconds(800), "after a whole rest")
        XCTAssertEqual(told.asked, ["film", "film"], "each visit asks the server once, as it opens")
    }

    /// The page handed another title while a trailer plays: the new title's visit begins.
    func test_behindATitlesPage_handedAnotherTitle_theNewTitlesVisitBegins() async throws {
        let (hero, told) = try preview(of: [clip("trailer", .trailer)], focused: false, in: .titlePage)
        await until("the trailer plays") { playing(hero.view) == "trailer" }

        let host = try XCTUnwrap(hero.view.window?.rootViewController)
        hero.view.configure(item: MediaItemRef(providerID: ref.providerID, itemID: "other"), host: host)

        await until("the new title is asked for its clips") { told.asked == ["film", "other"] }
        await until("and its trailer plays") { playing(hero.view) == "trailer" }
    }

    /// Behind a title's own page every clip starts muted, the theme video after the trailer too, while
    /// nobody presses the page's sound button.
    func test_behindATitlesPage_everyClipIsMuted() async throws {
        let (hero, _) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)], focused: false, in: .titlePage)

        await until("the trailer plays") { playing(hero.view) == "trailer" }
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, true, "the trailer is muted")
        await until("then the theme video") { playing(hero.view) == "theme" }
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, true, "and so is the theme video")
        XCTAssertFalse(hero.sound)
        XCTAssertFalse(hero.view.backdrop.remediaSound)
    }

    /// Backdrop off: a title's page asks its server for no clip and plays none. Switched on, its clip
    /// plays, and switched off while it plays, the clip is let go.
    func test_withBackdropOff_aTitlesPageAsksForNoClip_andSwitchedOffWhileOnePlays_letsItGo() async throws {
        switchesBack()
        RemediaTeasers.inBackdrop = false
        let (hero, told) = try preview(of: [clip("theme", .theme)], focused: false, in: .titlePage)

        try await Task.sleep(for: .milliseconds(900))   // three looks of the theme player
        XCTAssertEqual(told.asked, [], "with Backdrop off the server is asked for no clip")
        XCTAssertTrue(letGo(hero.view), "and none plays")

        RemediaTeasers.inBackdrop = true
        await until("switched on, the title's theme video plays") { playing(hero.view) == "theme" }
        RemediaTeasers.inBackdrop = false
        await until("and switched off while it plays, it is let go") { letGo(hero.view) }
    }

    /// tvOS's own setting still decides first: with Auto-Play Video Previews off, or Reduce Motion
    /// on, nothing plays behind a title's page whatever the switch says.
    func test_withTheSystemsVideoPreviewsOff_nothingPlaysBehindATitlesPage() async throws {
        let (hero, _) = try preview(of: [clip("theme", .theme)], focused: false, in: .titlePage)
        await until("the theme video plays") { playing(hero.view) == "theme" }

        HostPlatform.allowsVideoPreviews = { false }

        await until("tvOS's own setting lets it go, with the switch on") { letGo(hero.view) }
        XCTAssertTrue(RemediaTeasers.inBackdrop, "premise: the switch is on")
    }

    /// A trailer whose picture stands still behind a title's own page (a clip that stops arriving) gives
    /// way to the theme video: that page showed its theme video before it played trailers, so a trailer
    /// that stops must not cost the page it. In a top picture such a clip ends the visit, as before.
    /// Fails when a stalled trailer ends the page's visit on its picture.
    func test_behindATitlesPage_aTrailerWhosePictureStandsStill_givesWayToTheThemeVideo() async throws {
        let (hero, _) = try preview(of: [clip("trailer", .trailer), clip("theme", .theme)], still: .milliseconds(300),
                                    focused: false, in: .titlePage)
        await until("the trailer plays on") {
            playing(hero.view) == "trailer" && (hero.view.backdrop.layer.player?.currentTime().seconds ?? 0) > 0.5
        }

        hero.view.backdrop.layer.player?.pause()   // its picture stands still, as when a clip stops arriving

        await until("the theme video takes its place") { playing(hero.view) == "theme" }
        let moving = await moves(hero.view)
        XCTAssertTrue(moving, "and moves")
    }

    /// And where its server is slow to say where the theme video plays from, the stalled trailer's
    /// picture does not stand on the page: the visit ends on the page's own picture, as in a top
    /// picture. Fails when a picture that stands still is left there for as long as the server takes.
    func test_behindATitlesPage_aStalledTrailer_whoseThemeVideoIsSlowToBeNamed_endsOnThePagesPicture() async throws {
        let (hero, _) = try preview(of: [clip("trailer", .trailer), clip("slow-theme", .theme)], still: .milliseconds(300),
                                    focused: false, in: .titlePage)
        await until("the trailer plays on") {
            playing(hero.view) == "trailer" && (hero.view.backdrop.layer.player?.currentTime().seconds ?? 0) > 0.5
        }

        hero.view.backdrop.layer.player?.pause()

        await until("the picture that stands still is let go") { letGo(hero.view) }
    }

    /// A film's or a show's own page is the carousel's card, opened out, and its backdrop plays the
    /// title's clips: asked as the page opens, its trailer, then its theme video, and the page closing
    /// lets the clip go. Fails when the backdrop asks for a theme video alone, as it did before.
    func test_theBackdropOfATitlesOpenPage_playsItsTrailer_thenItsThemeVideo() async throws {
        switchesBack()
        let told = try handing([clip("trailer", .trailer), clip("theme", .theme)])
        let host = try page()
        let plane = BackdropPlaneView(frame: host.view.bounds)
        host.view.addSubview(plane)
        let layout = PreviewCarouselLayout()
        layout.itemCount = 1
        let cards = UICollectionView(frame: host.view.bounds, collectionViewLayout: layout)
        plane.configure(items: [JellyfinFixtures.mediaItem("film")])
        plane.sync(to: layout, offset: cards.contentOffset)
        func video(in view: UIView) -> ThemeVideoBackdropView? {
            view as? ThemeVideoBackdropView ?? view.subviews.lazy.compactMap { video(in: $0) }.first
        }

        plane.playThemeVideo(at: 0, host: host)   // as the carousel does once a title's card has opened out
        let view = try XCTUnwrap(video(in: plane), "the open card shows its title's clips")
        addTeardownBlock { @MainActor in view.setActive(false) }

        await until("the film's trailer plays behind its page") { playing(view) == "trailer" }
        XCTAssertEqual(told.asked, ["film"], "the film was asked for its clips once")
        await until("then its theme video") { playing(view) == "theme" }
        XCTAssertEqual(view.backdrop.layer.player?.isMuted, true, "with no sound")

        plane.stopThemeVideo()   // as the carousel does when the page closes
        await until("and the page closing lets the clip go") { letGo(view) }
    }

    /// A title's own page played a theme video for a title of any kind its server has one for (a
    /// music video, a home video), and still does: asked for its page, such a title has its theme
    /// videos, and is asked for no trailer. A top picture gives it no clip, as before. Fails when a
    /// title's page asks by a top picture's rule, which gives such a title nothing.
    func test_askedForItsOwnPage_aTitleOfAnotherKind_hasItsThemeVideos_andIsAskedForNoTrailer() async throws {
        server.respond("/Items/film", body: #"{"Id":"film","Type":"MusicVideo"}"#)
        server.respond("/Items/film/LocalTrailers", body: #"[{"Id":"trailer"}]"#)
        server.respond("/Items/film/ThemeVideos", body: #"{"Items":[{"Id":"theme"}]}"#)

        let clips = try await provider().remediaHeroClips(for: ref, themesOfAnyKind: true)

        XCTAssertEqual(clips, [clip("theme", .theme)], "its theme videos, as its page always played one")
        XCTAssertFalse(asked("/LocalTrailers"), "and it is asked for no trailer")
        let none = try await provider().remediaHeroClips(for: ref)
        XCTAssertTrue(none.isEmpty, "in a top picture such a title has no clip, as before")
    }

    /// Each switch is its own: the Hero Rotation switch is a top picture's, and a title's page does not read it.
    func test_theHeroRotationSwitch_isNotATitlesPages() async throws {
        switchesBack()
        RemediaTeasers.inHeroRotation = false
        let (hero, _) = try preview(of: [clip("theme", .theme)], focused: false, in: .titlePage)

        await until("a title's page plays whatever the Hero Rotation switch says") { playing(hero.view) == "theme" }
    }
}

// MARK: - A page's sound button

extension RemediaHeroPreviewTests {
    /// A row as a film's page builds one, before the page folds it: Play, Watched, Favorite, Details.
    /// It stands in a holder with a frame of its own, as the page's row stands in the card.
    private func pageRow() -> (holder: UIView, row: UIStackView, play: FocusableActionButton) {
        let row = UIStackView()
        row.translatesAutoresizingMaskIntoConstraints = false
        (row.axis, row.alignment, row.spacing) = (.horizontal, .center, HeroPillButton.rowGap)
        let play = FocusableActionButton.pill(title: "Play", systemImage: "play.fill").button
        row.addArrangedSubview(play)
        for glyph in ["checkmark", "heart", "text.page"] { row.addArrangedSubview(FocusableActionButton.circle(systemImage: glyph)) }
        let holder = UIView(frame: CGRect(x: 80, y: 400, width: 1200, height: 120))
        holder.addSubview(row)
        NSLayoutConstraint.activate([row.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
                                     row.centerYAnchor.constraint(equalTo: holder.centerYAnchor)])
        return (holder, row, play)
    }

    /// What a round button's glyph is: the description of a symbol's image names the symbol.
    private func glyph(of button: UIView) throws -> String {
        String(describing: try XCTUnwrap(button.subviews.lazy.compactMap { ($0 as? UIImageView)?.image }.first, "the button shows a glyph"))
    }

    /// The button stands last on the row under the title, after More. The page folds its row to Play,
    /// Watched and More, and does so again when Versions joins the row late: More then joins the row
    /// before the sound button, and More's list does not hold it. Fails when the button is put
    /// anywhere but last, when More lands after it, or when the fold takes it off the row.
    func test_aPagesSoundButton_isLastOnItsRow_andMoreJoinsTheRowBeforeIt() throws {
        let (holder, row, _) = pageRow()
        try page().view.addSubview(holder)
        XCTAssertNil(RemediaPageSound.button(in: row), "no clip, no button")

        RemediaPageSound.offer(false, in: row) {}
        let button = try XCTUnwrap(RemediaPageSound.button(in: row), "handed a state, the row has a sound button")
        XCTAssertTrue(row.arrangedSubviews.last === button, "last on the row")

        RemediaDetailRow.collapse(row)   // as the page does, also when Versions joins its row late
        let shown = row.arrangedSubviews.filter { !$0.isHidden }
        XCTAssertEqual(shown.count, 4, "Play, Watched, More and the sound button")
        XCTAssertEqual(shown.dropLast().last?.accessibilityLabel, "More", "More joins the row before the sound button")
        XCTAssertTrue(shown.last === button, "which is still last")
        XCTAssertEqual(RemediaDetailRow.more(in: row).count, 2, "More lists Favorite and Details, and no sound")
    }

    /// The button says whether sound is on, in its glyph and to VoiceOver, in the words the big
    /// picture's button uses. Fails when either state shows the other's glyph or says nothing.
    func test_aPagesSoundButton_saysItsState_inItsGlyph_andToVoiceOver() throws {
        let (holder, row, _) = pageRow()
        try page().view.addSubview(holder)
        RemediaPageSound.offer(false, in: row) {}
        let button = try XCTUnwrap(RemediaPageSound.button(in: row))
        XCTAssertEqual(button.accessibilityLabel, "Sound")
        XCTAssertEqual(button.accessibilityValue, "Off")
        let off = try glyph(of: button)
        XCTAssertTrue(off.contains("speaker.slash.fill"), "a crossed-out speaker while sound is off: \(off)")

        RemediaPageSound.offer(true, in: row) {}
        XCTAssertTrue(RemediaPageSound.button(in: row) === button, "the same button says the new state")
        XCTAssertEqual(button.accessibilityValue, "On")
        let on = try glyph(of: button)
        XCTAssertTrue(on.contains("speaker.wave.2.fill"), "a speaker with waves while sound is on: \(on)")
    }

    /// A press runs the handler the button was given last. Told to go, it is the row's button no
    /// longer at once, takes no press on its way out, and is off the row once it has faded; handed a
    /// state again while it is going, it stays. On a page on screen, so the going takes its time.
    /// Fails when an older handler still runs, when a going button takes a press, or when the going
    /// that was under way takes away a button that was handed a state again.
    func test_aPagesSoundButton_runsTheHandlerGivenLast_andGoesWhenToldTo() async throws {
        let (holder, row, _) = pageRow()
        try page().view.addSubview(holder)
        var first = 0, second = 0
        RemediaPageSound.offer(false, in: row) { first += 1 }
        RemediaPageSound.offer(false, in: row) { second += 1 }
        let button = try XCTUnwrap(RemediaPageSound.button(in: row))
        button.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual([first, second], [0, 1], "the handler given last is the one a press runs")

        RemediaPageSound.offer(nil, in: row) {}
        XCTAssertNil(RemediaPageSound.button(in: row), "told to go, it is the row's button no longer")
        XCTAssertFalse(button.isUserInteractionEnabled, "and takes no press on its way out")
        XCTAssertNotNil(button.superview, "it fades first")
        await until("then it is off the row") { button.superview == nil }

        RemediaPageSound.offer(true, in: row) {}
        RemediaPageSound.offer(nil, in: row) {}
        RemediaPageSound.offer(false, in: row) {}   // handed a state again while it was going
        try await Task.sleep(for: .milliseconds(500))   // longer than the going takes
        let again = try XCTUnwrap(RemediaPageSound.button(in: row), "the going that was under way does not take it away")
        XCTAssertTrue(row.arrangedSubviews.last === again)
        XCTAssertEqual(again.alpha, 1)
        XCTAssertEqual(again.accessibilityValue, "Off", "saying what it was handed last")
    }
}

// MARK: - A page's sound

extension RemediaHeroPreviewTests {
    /// A title's page with its row of buttons: the preview of `clips` made for a title's own page, and
    /// the row it was handed for its sound button, on the page the preview's view is on.
    private func pageWithRow(of clips: [RemediaHeroClip], rest: Duration = .zero, silent: Bool = false) throws
        -> (hero: RemediaHeroPreview, row: UIStackView, play: FocusableActionButton) {
        let (hero, _) = try preview(of: clips, rest: rest, focused: false, silent: silent, in: .titlePage)
        let (holder, row, play) = pageRow()
        hero.view.superview?.addSubview(holder)
        hero.tie(to: row)
        return (hero, row, play)
    }

    /// A title's page has a sound button while a clip plays behind it: the trailer, and the theme
    /// video after it. The button is not there while the page still shows its picture, is there
    /// once the trailer plays, stays for the theme video, and goes when the page lets its clip go.
    /// Fails when the button is there with no clip, when a playing clip has none, or when it
    /// outlives the clip.
    func test_behindATitlesPage_theSoundButtonIsOffered_onceAClipPlays_staysForTheThemeVideo_andGoesWithTheClip() async throws {
        let (hero, row, _) = try pageWithRow(of: [clip("trailer", .trailer), clip("theme", .theme)], rest: .milliseconds(600))
        XCTAssertNil(RemediaPageSound.button(in: row), "the page still shows its picture: no clip, no button")

        await until("the trailer plays, and the button is there") {
            playing(hero.view) == "trailer" && RemediaPageSound.button(in: row) != nil
        }
        let button = try XCTUnwrap(RemediaPageSound.button(in: row))
        XCTAssertEqual(button.accessibilityValue, "Off", "it says that the clip is muted")
        XCTAssertTrue(row.arrangedSubviews.last === button, "last on the row")

        await until("then the theme video") { playing(hero.view) == "theme" }
        slowed(hero.view)   // it plays once: slowed, it still plays when the button is read
        try await Task.sleep(for: .milliseconds(400))   // longer than a button takes to go
        XCTAssertTrue(RemediaPageSound.button(in: row) === button, "the button stays for the theme video")

        hero.view.setActive(false)   // the page lets its clip go
        await until("with the clip, the button goes") { RemediaPageSound.button(in: row) == nil }
    }

    /// A title with a theme video and no trailer: the button is there once the theme video's picture
    /// shows and moves. Fails when only a trailer brings the button.
    func test_behindATitlesPage_aThemeVideoAlone_hasTheSoundButton_onceItPlays() async throws {
        let (hero, row, _) = try pageWithRow(of: [clip("theme", .theme)])
        await until("the theme video plays, and the button is there") {
            playing(hero.view) == "theme" && RemediaPageSound.button(in: row) != nil
        }
        XCTAssertEqual(RemediaPageSound.button(in: row)?.accessibilityValue, "Off")
    }

    /// Select on the button switches the clip that plays at once, and the theme video
    /// after the trailer starts the same way. Through the row's own button. Fails when a press of the
    /// page's button switches nothing, waits for the next clip, or when the theme video starts muted
    /// after a trailer that had its sound.
    func test_behindATitlesPage_aPressGivesTheClipItsSound_andTheThemeVideoAfterTheTrailerStartsWithIt() async throws {
        let (hero, row, _) = try pageWithRow(of: [clip("trailer", .trailer), clip("theme", .theme)], silent: true)
        await until("the trailer plays, and the button is there") {
            playing(hero.view) == "trailer" && RemediaPageSound.button(in: row) != nil
        }
        let button = try XCTUnwrap(RemediaPageSound.button(in: row))
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, true, "premise: the trailer starts muted")

        button.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, false, "a press gives the clip that plays its sound, at once")
        XCTAssertEqual(button.accessibilityValue, "On", "and the button says so")

        await until("then the theme video") { playing(hero.view) == "theme" }
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, false, "which starts with its sound")

        button.sendActions(for: .primaryActionTriggered)   // well over the button's own 0.3 s between presses
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, true, "a second press mutes it")
        XCTAssertEqual(button.accessibilityValue, "Off")
    }

    /// Sound goes off again when the viewer moves away. Behind a title's own page,
    /// moving away is focus leaving the page's row of buttons: down to the rows under the title, into a
    /// menu or a page over this one, to Who's Watching, which a held Play/Pause puts over the page
    /// while its clip plays on. The clip is muted there and then, and a clip that starts later is
    /// muted too. Focus that moves along the row keeps the sound. With tvOS's own focus, in a key
    /// window. Fails when the clip keeps its sound once focus is off the row, when only the flag for
    /// later clips is set, or when a move along the row mutes it.
    func test_behindATitlesPage_focusOffItsRow_mutesTheClipThatPlays_andFocusAlongTheRowKeepsItsSound() async throws {
        let (hero, _) = try preview(of: [clip("theme", .theme)], focused: false, silent: true, in: .titlePage)
        let (holder, row, play) = pageRow()
        // Not on the row: a card under the title, a line of a menu, a face of Who's Watching.
        let elsewhere = FocusableActionButton.circle(systemImage: "star")
        elsewhere.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(elsewhere)
        NSLayoutConstraint.activate([elsewhere.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 900),
                                     elsewhere.centerYAnchor.constraint(equalTo: holder.centerYAnchor)])
        try await key(holding: holder, focusOn: play)
        hero.tie(to: row)
        await until("the theme video plays, and the button is there") {
            playing(hero.view) == "theme" && RemediaPageSound.button(in: row) != nil
        }
        slowed(hero.view)   // it plays once: slowed, it plays on while focus moves
        let button = try XCTUnwrap(RemediaPageSound.button(in: row))
        try await focus(button)
        XCTAssertTrue(button.isFocused, "premise: tvOS's focus is on the sound button")
        button.sendActions(for: .primaryActionTriggered)
        let player = try XCTUnwrap(hero.view.backdrop.layer.player)
        XCTAssertFalse(player.isMuted, "premise: the clip has its sound")

        try await focus(play)   // along the row
        XCTAssertTrue(play.isFocused, "premise: focus has moved along the row, to Play")
        try await Task.sleep(for: .milliseconds(400))   // longer than a focus move takes to be heard
        XCTAssertFalse(player.isMuted, "focus along the row keeps the sound")
        XCTAssertTrue(hero.sound)

        try await focus(elsewhere)   // off the row
        XCTAssertTrue(elsewhere.isFocused, "premise: focus is off the page's row")
        await until("focus off the row mutes the clip") { player.isMuted }
        XCTAssertTrue(hero.view.backdrop.layer.player === player, "the same clip, which plays on")
        XCTAssertFalse(hero.sound)
        XCTAssertFalse(hero.view.backdrop.remediaSound, "and a clip that starts later is muted too")
        XCTAssertEqual(RemediaPageSound.button(in: row)?.accessibilityValue, "Off", "the button says so")
    }

    /// Clips are always muted by default. A page left with sound on and opened again
    /// while its clip is still fading out: the theme player then hands over the new visit's clip with
    /// no word of having let the old one go. The new visit's clip is muted all the same. Fails when
    /// sound switched on in one visit is still on in the next.
    func test_behindATitlesPage_everyVisitStartsMuted_thoughSoundWasOnWhenThePageWasLeft() async throws {
        let (hero, row, _) = try pageWithRow(of: [clip("theme", .theme)], silent: true)
        await until("the theme video plays, its picture up: the button is there") {
            playing(hero.view) == "theme" && RemediaPageSound.button(in: row) != nil
        }
        hero.soundPressed()
        let before = try XCTUnwrap(hero.view.backdrop.layer.player)
        XCTAssertFalse(before.isMuted, "premise: the clip has its sound")

        hero.view.setActive(false)   // the page is left: its clip fades out
        XCTAssertFalse(letGo(hero.view), "premise: the clip still fades out, so nothing has said it was let go")
        hero.view.setActive(true)    // and is opened again inside that fade
        await until("the next visit's clip plays") {
            guard let player = hero.view.backdrop.layer.player else { return false }
            return player !== before && playing(hero.view) == "theme"
        }
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, true, "every visit starts muted")
        XCTAssertFalse(hero.sound)
    }

    /// Sound goes back off when the app is left, behind a title's page as in a top picture. A preview
    /// on a center of the test's own: nothing here leaves the test app. Fails when a title's page does
    /// not follow the app being left.
    func test_behindATitlesPage_theAppBeingLeft_switchesSoundBackOff() async throws {
        _ = try handing([clip("theme", .theme)], silent: true)
        let center = NotificationCenter(), hero = RemediaHeroPreview(in: .titlePage, center: center)
        let host = try page(), view = hero.view
        view.frame = CGRect(x: 0, y: 0, width: 640, height: 360)
        host.view.addSubview(view)
        view.configure(item: ref, host: host)
        view.setActive(true)
        addTeardownBlock { @MainActor in view.setActive(false) }
        await until("the theme video plays") { playing(view) == "theme" }
        hero.soundPressed()
        XCTAssertTrue(hero.sound, "premise: sound is on")

        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        await until("sound is back off") { !hero.sound }
    }

    /// Who's Watching is a window of its own, which a held Play/Pause puts over the page while its
    /// clip plays on. Seen in a walk: tvOS left focus on the page's sound button under it (the window
    /// came up with no face in focus), so the clip kept its sound there and the button still said On
    /// afterwards. A window above the clip's own that takes the remote is therefore moving away by
    /// itself, with no word of focus. One that is no higher is not over the page: a test's page loses
    /// the remote to the app's own window now and then. On a center of the test's own, with windows
    /// that are never shown, so no word of focus reaches the preview, as in the walk. Fails when the
    /// clip keeps its sound under such a window, or when any window that takes the remote mutes it.
    func test_behindATitlesPage_aWindowOverThePageTakingTheRemote_mutesTheClip_withNoWordOfFocus() async throws {
        _ = try handing([clip("theme", .theme)], silent: true)
        let center = NotificationCenter(), hero = RemediaHeroPreview(in: .titlePage, center: center)
        let host = try page(), view = hero.view
        view.frame = CGRect(x: 0, y: 0, width: 640, height: 360)
        host.view.addSubview(view)
        view.configure(item: ref, host: host)
        view.setActive(true)
        addTeardownBlock { @MainActor in view.setActive(false) }
        await until("the theme video plays") { playing(view) == "theme" }
        slowed(view)   // it plays once: slowed, it plays on while the windows take the remote
        hero.soundPressed()
        let player = try XCTUnwrap(view.backdrop.layer.player)
        XCTAssertFalse(player.isMuted, "premise: the clip has its sound")
        let scene = try XCTUnwrap(view.window?.windowScene)
        let beside = UIWindow(windowScene: scene), over = UIWindow(windowScene: scene)
        over.windowLevel = .normal + 1   // Who's Watching's own level

        center.post(name: UIWindow.didBecomeKeyNotification, object: beside)
        try await Task.sleep(for: .milliseconds(400))   // longer than the notice takes to be heard
        XCTAssertFalse(player.isMuted, "a window that is no higher keeps the sound")
        XCTAssertTrue(hero.sound)

        center.post(name: UIWindow.didBecomeKeyNotification, object: over)
        await until("a window over the page mutes the clip") { player.isMuted }
        XCTAssertTrue(view.backdrop.layer.player === player, "the same clip, which plays on")
        XCTAssertFalse(hero.sound)
        XCTAssertFalse(view.backdrop.remediaSound, "and a clip that starts later is muted too")
    }

    /// A page with no clip has no button, and every clip starts muted. A trailer alone,
    /// given its sound, then over: no clip is left behind the page, so sound is off again, for a
    /// button still in focus to say and for whatever plays there next. Fails when sound outlives the
    /// page's last clip.
    func test_behindATitlesPage_aTrailerAloneOver_soundIsOffAgain() async throws {
        let (hero, row, _) = try pageWithRow(of: [clip("trailer", .trailer)], silent: true)
        await until("the trailer plays, and the button is there") {
            playing(hero.view) == "trailer" && RemediaPageSound.button(in: row) != nil
        }
        hero.soundPressed()
        XCTAssertTrue(hero.view.backdrop.remediaSound, "premise: sound is on")

        await until("the trailer is over, and the page is back on its picture") { letGo(hero.view) }
        XCTAssertFalse(hero.sound, "no clip is left, so sound is off")
        XCTAssertFalse(hero.view.backdrop.remediaSound, "for whatever plays there next")
    }

    /// Behind a title's own page the trailer plays, then the theme videos, and then the page is
    /// back on its picture. A page's theme video plays once, so the page's last clip is over
    /// as a trailer alone is. With sound switched on at the trailer, the theme video starts with it,
    /// and once the theme video is over no clip is left behind the page: sound is off, and the button,
    /// which nothing holds focus on, goes. Fails when a theme video behind a page is left to loop,
    /// when sound outlives the page's last clip, or when the button stays with no clip.
    func test_behindATitlesPage_theLastThemeVideoOver_soundIsOffAgain_andTheButtonGoes() async throws {
        let (hero, row, _) = try pageWithRow(of: [clip("trailer", .trailer), clip("theme", .theme)], silent: true)
        await until("the trailer plays, and the button is there") {
            playing(hero.view) == "trailer" && RemediaPageSound.button(in: row) != nil
        }
        hero.soundPressed()
        await until("then the theme video") { playing(hero.view) == "theme" }
        XCTAssertEqual(hero.view.backdrop.layer.player?.isMuted, false, "premise: it starts with its sound")
        XCTAssertNotNil(RemediaPageSound.button(in: row), "premise: the button is there for it")

        await until("the theme video is over, and the page is back on its picture") { letGo(hero.view) }
        XCTAssertFalse(hero.sound, "no clip is left, so sound is off")
        XCTAssertFalse(hero.view.backdrop.remediaSound, "for whatever plays there next")
        await until("with no clip, the button goes") { RemediaPageSound.button(in: row) == nil }
    }

    /// The big picture's rule, found there in a walk: a button never goes from under the remote. A
    /// trailer alone, with tvOS's own focus on the page's sound button: the trailer over, the button
    /// stays and says Off, a press switches nothing (no clip follows on a page), and it goes once
    /// focus is off it. Fails when the button goes while it holds focus, when a press with no clip
    /// switches sound on, or when it stays after focus has moved to Play.
    func test_behindATitlesPage_aButtonInFocus_staysWhenItsClipIsOver_aPressThenSwitchesNothing_andItGoesOnceFocusIsOffIt() async throws {
        let (hero, _) = try preview(of: [clip("trailer", .trailer)], focused: false, silent: true, in: .titlePage)
        let (holder, row, play) = pageRow()
        try await key(holding: holder, focusOn: play)
        hero.tie(to: row)
        await until("the trailer plays, and the button is there") { RemediaPageSound.button(in: row) != nil }
        let button = try XCTUnwrap(RemediaPageSound.button(in: row))
        try await focus(button)
        XCTAssertTrue(button.isFocused, "premise: tvOS's focus is on the sound button")

        await until("the trailer is over, and the page is back on its picture") { letGo(hero.view) }
        try await Task.sleep(for: .milliseconds(500))   // longer than a button takes to go
        XCTAssertTrue(RemediaPageSound.button(in: row) === button, "the clip over, the button in focus stays")
        XCTAssertTrue(button.isFocused)
        XCTAssertEqual(button.alpha, 1)
        XCTAssertEqual(button.accessibilityValue, "Off")

        button.sendActions(for: .primaryActionTriggered)
        XCTAssertFalse(hero.sound, "with no clip behind the page, a press switches nothing")
        XCTAssertEqual(button.accessibilityValue, "Off")

        try await focus(play)
        XCTAssertTrue(play.isFocused, "premise: focus has moved to Play")
        await until("with focus off it and no clip, the button goes") { RemediaPageSound.button(in: row) == nil }
        XCTAssertTrue(play.isFocused, "and focus stays on Play")
    }
}

// MARK: - A film's open page

extension RemediaHeroPreviewTests {
    /// A press of the remote, for a page that reads `pressesBegan`.
    private final class Press: UIPress {
        private let pressed: UIPress.PressType
        init(_ type: UIPress.PressType) {
            pressed = type
            super.init()
        }
        override var type: UIPress.PressType { pressed }
    }

    /// A film's own page on the simulator's screen, as a tile's More Info opens it: the carousel's
    /// card, opened out, with `clips` as the film's. Hands back the page, the view its clips play in
    /// and its row of buttons, once the film's first clip plays.
    private func openPage(playing clips: [RemediaHeroClip]) async throws
        -> (page: PreviewCarouselViewController, video: ThemeVideoBackdropView, row: UIStackView) {
        switchesBack()
        _ = try handing(clips, silent: true)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene), host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true; appWindow?.makeKey() }
        let page = PreviewCarouselViewController(items: [JellyfinFixtures.mediaItem("film")], selectedIndex: 0, sourceFrame: .zero,
                                                 sourceTarget: nil, standaloneDetail: true, onDismiss: { _ in })
        host.present(page, animated: false)
        func video(in view: UIView) -> ThemeVideoBackdropView? {
            view as? ThemeVideoBackdropView ?? view.subviews.lazy.compactMap { video(in: $0) }.first
        }
        await until("the film's first clip plays behind its open page") {
            video(in: page.view).flatMap { playing($0) } == clips.first?.ref.itemID
        }
        let view = try XCTUnwrap(video(in: page.view))
        addTeardownBlock { @MainActor in view.setActive(false) }
        return (page, view, try XCTUnwrap(page.remediaRow, "the open card has a row of buttons"))
    }

    /// A film's page has a sound button for the clip that plays behind it. On the film's
    /// real page (the carousel's card, opened out), the row under the title has the sound button, last,
    /// once the trailer plays, and its press gives the clip its sound. Pins the lines marked "Remedia:"
    /// that hand the row over: `remediaRow` in `MediaDetailChromeView`, `PreviewCardView` and
    /// `PreviewCarouselViewController`, and `tie(to:)` in `BackdropPlaneView.playThemeVideo`. Fails when
    /// the open page's row gets no button, or when its press does not reach the page's clip.
    func test_aFilmsOpenPage_hasTheSoundButtonOnItsRow_whileItsTrailerPlays_andAPressGivesTheClipItsSound() async throws {
        let (_, video, row) = try await openPage(playing: [clip("trailer", .trailer), clip("theme", .theme)])
        await until("the row under the title has the sound button") { RemediaPageSound.button(in: row) != nil }
        let button = try XCTUnwrap(RemediaPageSound.button(in: row))
        XCTAssertTrue(row.arrangedSubviews.last === button, "last on the row")
        XCTAssertEqual(button.accessibilityValue, "Off")
        XCTAssertEqual(video.backdrop.layer.player?.isMuted, true, "the trailer starts muted")

        button.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(video.backdrop.layer.player?.isMuted, false, "a press gives the clip its sound")
        XCTAssertEqual(button.accessibilityValue, "On")
    }

    /// Down from the row goes to the rows under the title, where the clip plays on behind the page. The
    /// page switches its whole row of buttons off there, and the sound button is on that row: focus
    /// cannot come to it from below. (That the clip is muted once focus is down there is the preview's
    /// rule for focus off the row, tested with tvOS's own focus and walked with the remote.) Fails when
    /// the sound button stands anywhere the page does not switch off with its row.
    func test_aFilmsOpenPage_downInItsRows_theSoundButtonTakesNoFocus() async throws {
        let (page, video, row) = try await openPage(playing: [clip("theme", .theme)])
        await until("the row under the title has the sound button") { RemediaPageSound.button(in: row) != nil }
        slowed(video)   // it plays once: slowed, it plays on while the page slides down
        let button = try XCTUnwrap(RemediaPageSound.button(in: row))
        func takesFocus() -> Bool { sequence(first: button as UIView, next: \.superview).allSatisfy(\.isUserInteractionEnabled) }
        XCTAssertTrue(takesFocus(), "premise: on the open page nothing keeps focus from the button")

        page.pressesBegan([Press(.downArrow)], with: nil)   // Down: to the rows under the title
        await until("down there the row takes no focus, its sound button neither") { !takesFocus() }
        XCTAssertTrue(RemediaPageSound.button(in: row) === button, "the button is on its row still, not on its way out")
    }

    /// A page that goes (closed with Menu, collapsed back into the carousel, covered): UIKit tells it
    /// so, and it lets its clip go, which fades out. Its row has no sound button from that moment,
    /// though the clip still fades, and sound is off for whatever plays next. The test says what UIKit
    /// says at a dismissal's first step: Menu itself closes a page opened by itself a turn later, when
    /// its fade begins. Pins the line marked "Remedia:" in `BackdropPlaneView.stopThemeVideo`. Fails
    /// when a page that goes keeps its button until the clip has faded, or when sound stays on meanwhile.
    func test_aFilmsOpenPage_asItGoes_hasNoSoundButton_thoughItsClipStillFades_andSoundIsOff() async throws {
        let (page, video, row) = try await openPage(playing: [clip("theme", .theme)])
        await until("the row under the title has the sound button") { RemediaPageSound.button(in: row) != nil }
        try XCTUnwrap(RemediaPageSound.button(in: row)).sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(video.backdrop.remediaSound, "premise: sound is on")

        page.beginAppearanceTransition(false, animated: true)   // UIKit's word that the page is going
        XCTAssertFalse(letGo(video), "premise: its clip still fades out")
        XCTAssertNil(RemediaPageSound.button(in: row), "the page going, its row has no sound button")
        XCTAssertFalse(video.backdrop.remediaSound, "and sound is off for whatever plays next")
        page.endAppearanceTransition()
        await until("the clip is let go") { letGo(video) }
    }
}
