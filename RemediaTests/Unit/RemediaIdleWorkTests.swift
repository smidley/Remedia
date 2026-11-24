// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaIdleWorkTests.swift
//  RemediaTests
//
//  Work the app did for nothing, and no longer does: a database nothing reads, a row for a
//  library the app hides, and work for a backend the app does not have. (The test of a top picture
//  that stays put while the app is not in front needs a page with a top picture, and is with the other
//  tests of a top picture's timer in `RemediaScopeTests.swift`.) An extension of
//  `RemediaScopeTests`, for its set-up and tear-down, in a file of its own.
//

import XCTest
@testable import Remedia

extension RemediaScopeTests {

    // MARK: - The database nothing reads

    /// The path of every file this process holds open.
    private func openFiles() -> [String] {
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return (0..<getdtablesize()).compactMap { descriptor in
            fcntl(descriptor, F_GETPATH, &path) == -1 ? nil : String(cString: path)
        }
    }

    /// The app used to open a SwiftData store of seven models before the first frame of every launch,
    /// and stopped when it would not open. Nothing in the app reads or writes it. The tests run
    /// inside the app, so what the app opened as it started is still open here.
    func test_theApp_holdsNoDatabaseOpen_thatNothingReads() {
        let stores = openFiles().filter { URL(fileURLWithPath: $0).lastPathComponent.contains(".store") }

        XCTAssertEqual(stores.map { URL(fileURLWithPath: $0).lastPathComponent }, [],
                       "the app opened a database as it started, and nothing in it reads one")
    }

    // MARK: - A row for a library the app hides

    /// Music is left out (`RemediaScope.music`), and each Jellyfin music library was still asked for
    /// its newest albums at every read of the servers, inside the wait before Home's first rows, for
    /// a row nothing shows. `ServerDataStore.load(from:)` is pinned by
    /// `test_load_keepsVideoPhotoAndMusicLibraries`, so the kinds are handed in where the servers
    /// are read, which is the line marked "Remedia:" in `reload()`.
    func test_readingTheServers_asksNoLibraryTheAppHidesForItsNewest() async throws {
        let jellyfin = StubMediaProvider(id: "jellyfin:scope-test", kind: .jellyfin)
        func library(_ id: String, _ kind: MediaLibrary.LibraryKind) -> MediaLibrary {
            MediaLibrary(id: id, providerID: jellyfin.id, title: id, kind: kind)
        }
        func newest(in library: String) -> MediaHub {
            MediaHub(id: "\(library).recentlyAdded", providerID: jellyfin.id, title: "Recently Added", style: .shelf,
                     items: [JellyfinFixtures.mediaItem("new-in-\(library)", providerID: jellyfin.id)])
        }
        jellyfin.libraryList = [library("films", .movies), library("albums", .music)]
        jellyfin.hubsByLibrary = ["films": [newest(in: "films")], "albums": [newest(in: "albums")]]
        let links = DeepLinkHandler.shared
        let wasReady = links.isShellReady
        MediaProviderRegistry.shared.register(jellyfin)
        addTeardownBlock { @MainActor in
            MediaProviderRegistry.shared.unregister(providerID: jellyfin.id)
            links.isShellReady = wasReady
        }
        let account = JellyfinSession.Account(
            serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "scope-test",
            serverName: "Den", userID: "u1", userName: "scott")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        let store = ServerDataStore(observesRefresh: false)

        store.reload()
        for _ in 0..<250 where store.isLoading || store.homeRows.isEmpty { try await Task.sleep(for: .milliseconds(20)) }

        // What this store holds is what it asked for. (No count of the stand-in's requests: it is registered
        // under the signed-in id, so the app's own store asks it too when it happens to read its servers.)
        XCTAssertEqual(store.homeRows.map(\.id), ["jellyfin:scope-test|films.recentlyAdded"],
                       "the film library has its row, and none was fetched for a library the app hides")
        XCTAssertEqual(store.libraries.map(\.id), ["films", "albums"],
                       "the store still knows the library: only its row is not asked for")
    }

    // MARK: - Work for a backend the app does not have

    /// A top picture's backdrop was read for its title (more picture downloads, a logo match, and
    /// Vision's text recognition at up to three sizes) to decide whether to swap in TMDB's textless
    /// one. Only the backend can name that picture, and Remedia has none (`RemediaScope.backend`),
    /// so the swap could not happen. (The check's answer is kept thirty days, `ArtworkTitleCheck`,
    /// so the work was once for a backdrop and its title.) Pins the line marked "Remedia:" in
    /// `HeroBackdropView.setBackdrop`. Read from the view's own task: the check runs for seconds on
    /// a queue of its own, and a test that waited for it to not happen would only be slow.
    func test_aTopPicturesBackdrop_isNotReadForItsTitle_whileNoBackendCouldSwapIt() throws {
        XCTAssertFalse(RemediaScope.backend, "premise: with a backend the check has its use, and this test goes")
        let hero = HeroBackdropView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        func titleCheck() throws -> Any? {
            let kept = try XCTUnwrap(Mirror(reflecting: hero).children.first { $0.label == "textlessTask" },
                                     "the top picture no longer keeps its title check as `textlessTask`: read `HeroBackdropView` again")
            return Mirror(reflecting: kept.value).children.first?.value
        }
        XCTAssertNil(try titleCheck(), "premise: no check before there is a backdrop")
        let backdrop = try XCTUnwrap(URL(string: "https://remedia-test.invalid/idle-work-backdrop.png"))

        hero.setBackdrop(url: backdrop,
                         titleCheck: HeroTitleCheck(logo: nil, title: "Paper Boats", tmdb: (id: 1, type: .movie)))

        XCTAssertNil(try titleCheck(), "the backdrop is read for its title, for a swap no backend can answer")
    }

    /// Each title's start did two things for the backend alone: it loaded the player's cast and
    /// trivia panel, and it looked for a logo the title does not carry. For a Jellyfin episode each
    /// began by asking the server for the whole series, to find the id to ask the backend by. The
    /// panel then stayed empty and no logo came. A real start, on a real file in the engine, of an
    /// episode whose show has no logo. Pins the lines marked "Remedia:" where
    /// `PlayerContainerViewController` starts the loads, and the one in `fetchTitleLogoIfNeeded`.
    func test_anEpisodeThatStarts_asksItsServerForNoSeries_whileNoBackendCouldUseIt() async throws {
        XCTAssertFalse(RemediaScope.backend, "premise: with a backend the series is asked for, and this test goes")
        let bundle = Bundle(for: RemediaScopeTests.self)
        let clip = try XCTUnwrap(bundle.url(forResource: "muted-subtitles", withExtension: "mkv")
            ?? bundle.url(forResource: "muted-subtitles", withExtension: "mkv", subdirectory: "Fixtures"))
        let server = StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin)
        let episode = JellyfinFixtures.mediaItem("episode-1", kind: .episode, grandparent: "show-1")
        XCTAssertNil(episode.artwork.logo ?? episode.grandparentArtwork?.logo, "premise: neither the episode nor its show has a logo")
        let file = MediaSource(id: "a", container: "mkv", duration: 40, bitrate: nil, fileSize: nil, fileName: nil,
                               versionName: nil, videoResolution: "sd", videoTracks: [], audioTracks: [],
                               subtitleTracks: [], streamKind: .directPlay, streamURL: clip)
        let detail = MediaItemDetail(item: episode, tagline: nil, genres: [], studios: [], cast: [], directors: [],
                                     writers: [], chapters: [], mediaSources: [file], trailerURL: nil,
                                     contentRating: nil, nextEpisode: nil, collections: [])
        let playback = ProviderPlayback(
            provider: server, item: episode, detail: detail,
            stream: StreamInfo(source: file, playSessionID: "session", trackInfoAvailable: true),
            extras: PlaybackExtras())
        let player = UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil)
        let page = PlayerPresenter.makeViewController(viewModel: player)
        page.loadViewIfNeeded()   // the page binds its controls, and with them the loads that follow each title
        let start = Task { @MainActor in await player.startPlayback() }
        addTeardownBlock { @MainActor in
            await start.value
            player.stopPlayback()
        }

        // The hand-over to the engine comes after everything a start asks of the server for itself.
        for _ in 0..<500 where player.aetherPlayer == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(player.aetherPlayer, "premise: the episode started")
        try await Task.sleep(for: .milliseconds(500))   // and what a start sets off runs a turn or two later

        XCTAssertEqual(server.playbackCalls.filter { $0 == "detail(show-1)" }, [],
                       "the episode's series was asked of the server, for a panel and a logo only the backend could fill")
    }
}
