// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

@MainActor
final class ShellSidebarModelTests: XCTestCase {

    private func sections(_ servers: [(providerID: String, name: String, libraries: [MediaLibrary])]) -> [ShellSidebarSection] {
        ShellSidebarModel.sections(
            libraries: servers.flatMap { server in server.libraries.map { SidebarLibrary($0, serverName: server.name) } },
            liveTVSources: [], combineLiveTV: true,
            profileName: "Bain")
    }

    func test_favorites_showWithAnyMediaServer_andLeadBesideHome() {
        func tabs(showFavorites: Bool, hasServer: Bool) -> [SidebarTab] {
            ShellSidebarModel.sections(
                libraries: [], liveTVSources: [], combineLiveTV: true,
                showFavorites: showFavorites,
                profileName: "Bain", hasMediaServer: hasServer)
                .flatMap(\.items).map(\.tab)
        }
        XCTAssertEqual(tabs(showFavorites: true, hasServer: true),
                       [.account, .search, .home, .favorites, .settings])
        XCTAssertFalse(tabs(showFavorites: false, hasServer: true).contains(.favorites))
        XCTAssertFalse(tabs(showFavorites: true, hasServer: false).contains(.favorites))
    }

    func test_favorites_areOffUnlessAskedFor() {
        let rows = ShellSidebarModel.arrangeableRows(libraries: [], liveTVSources: [], combineLiveTV: true)
        XCTAssertFalse(rows.contains { $0.key == SidebarArrangement.favorites })
    }

    private func tabs(hasServer: Bool, liveTV: Bool, libraries: [MediaLibrary] = [],
                      playlistServers: [PlaylistServer] = []) -> [SidebarTab] {
        let source = LiveTVDataStore.LiveTVSourceInfo(
            id: "m3u", sourceType: .genericM3U, displayName: "IPTV", channelCount: 10, isConnected: true, lastSync: nil)
        return ShellSidebarModel.sections(
            libraries: libraries.map { SidebarLibrary($0, serverName: "Angel") },
            liveTVSources: liveTV ? [source] : [], combineLiveTV: true,
            profileName: "Account", hasMediaServer: hasServer,
            playlistServers: playlistServers)
            .flatMap(\.items).map(\.tab)
    }

    func test_profileName_isTheFirstSignedInUser() {
        XCTAssertEqual(ShellSidebarModel.profileName([nil, "second-user"]), "second-user")
        XCTAssertEqual(ShellSidebarModel.profileName(["jf", "second-user"]), "jf")
    }

    func test_profileName_skipsEmptyNames_andFallsBackToAccount() {
        XCTAssertEqual(ShellSidebarModel.profileName(["", "second-user"]), "second-user")
        XCTAssertEqual(ShellSidebarModel.profileName([nil, nil]), String(localized: "Account"))
    }

    private let movies = MediaLibrary(id: "1", providerID: "jellyfin:primary", title: "Movies", kind: .movies)
    private let shows = MediaLibrary(id: "2", providerID: "jellyfin:primary", title: "TV Shows", kind: .shows)
    private let testMovies = MediaLibrary(id: "1", providerID: "jellyfin:test", title: "Movies", kind: .movies)

    private let primary = PlaylistServer(providerID: "jellyfin:primary", name: "Angel", serverID: "jellyfin:primary")

    private func server(_ providerID: String, _ name: String) -> PlaylistServer {
        PlaylistServer(providerID: providerID, name: name, serverID: providerID)
    }

    /// The arrangeable sections alone: no profile, Search/Home or Settings.
    private func middle(_ libraries: [SidebarLibrary], playlistServers: [PlaylistServer] = []) -> [ShellSidebarSection] {
        Array(ShellSidebarModel.sections(libraries: libraries, liveTVSources: [], combineLiveTV: true,
                                         // The libraries' order as the profile stored it.
                                         order: SidebarArrangement.seed(libraryOrder: libraries.map(\.key), liveTVAbove: false),
                                         profileName: "Bain",
                                         playlistServers: playlistServers).dropFirst(2).dropLast())
    }

    /// The first server's Movies, then each other server's libraries, grouped.
    private func playlistSections(_ playlistServers: [PlaylistServer],
                                  _ servers: [(providerID: String, name: String, libraries: [MediaLibrary])]) -> [ShellSidebarSection] {
        middle([SidebarLibrary(movies, serverName: "Angel")]
                + servers.flatMap { server in server.libraries.map { SidebarLibrary($0, serverName: server.name) } },
               playlistServers: playlistServers)
    }

    func test_liveTVOnly_hidesServerTabs_andHome() {
        XCTAssertEqual(tabs(hasServer: false, liveTV: true), [.account, .liveTV(sourceId: nil), .settings])
    }

    func test_nothingConnected_keepsHomeForTheWelcome() {
        XCTAssertEqual(tabs(hasServer: false, liveTV: false), [.account, .home, .settings])
    }

    func test_withServer_keepsEveryTab() {
        XCTAssertEqual(tabs(hasServer: true, liveTV: true, libraries: [movies], playlistServers: [primary]),
                       [.account, .search, .home, .providerLibrary(providerID: "jellyfin:primary", libraryID: "1"),
                        .playlists(providerID: "jellyfin:primary"), .liveTV(sourceId: nil), .settings])
    }

    func test_playlistsRow_onlyForServersWithPlaylists() {
        let office = [MediaLibrary(id: "1", providerID: "jellyfin:office", title: "Movies", kind: .movies)]
        let jf = [MediaLibrary(id: "lib-m", providerID: "jellyfin:srv", title: "Movies", kind: .movies)]

        let all = playlistSections([server("jellyfin:srv", "jellyfin-test")],
                                   [("jellyfin:office", "Office", office), ("jellyfin:srv", "jellyfin-test", jf)])

        XCTAssertEqual(all.flatMap(\.items).filter { $0.title == "Playlists" }.map(\.tab),
                       [.playlists(providerID: "jellyfin:srv")])
        XCTAssertTrue(playlistSections([], [("jellyfin:office", "Office", office)]).flatMap(\.items).allSatisfy { $0.title != "Playlists" })
    }

    func test_playlistsRow_isLastInItsServerSection() {
        let jf = [MediaLibrary(id: "lib-m", providerID: "jellyfin:srv", title: "Movies", kind: .movies),
                  MediaLibrary(id: "lib-t", providerID: "jellyfin:srv", title: "TV Shows", kind: .shows)]

        let section = playlistSections([server("jellyfin:srv", "jellyfin-test")], [("jellyfin:srv", "jellyfin-test", jf)])
            .first { $0.title == "jellyfin-test" }

        XCTAssertEqual(section?.items.map(\.title), ["Movies", "TV Shows", "Playlists"])
        XCTAssertEqual(section?.items.last?.icon, "list.bullet.rectangle")
    }

    func test_playlistsRow_survivesEveryLibraryHidden() {
        let all = playlistSections([server("jellyfin:srv", "jellyfin-test")], [("jellyfin:srv", "jellyfin-test", [])])

        XCTAssertEqual(all.first { $0.title == "jellyfin-test" }?.items.map(\.tab),
                       [.playlists(providerID: "jellyfin:srv")])
        let primaryOnly = middle([], playlistServers: [primary])
        XCTAssertEqual(primaryOnly.first { $0.title == "Angel" }?.items.map(\.tab),
                       [.playlists(providerID: "jellyfin:primary")])
    }

    func test_playlistsRow_mixedServers_joinsLibrariesWithABadge() {
        let mixed = middle(
            [SidebarLibrary(movies, serverName: "Angel"), SidebarLibrary(testMovies, serverName: "Test"),
             SidebarLibrary(shows, serverName: "Angel")],
            playlistServers: [primary])

        XCTAssertEqual(mixed.map(\.title), [nil])
        XCTAssertEqual(mixed.first?.items.last?.tab, .playlists(providerID: "jellyfin:primary"))
        XCTAssertEqual(mixed.first?.items.last?.badge, "Angel")
    }

    func test_jellyfinLibraries_getAServerNamedSection_withProviderTabs() {
        let libs = [MediaLibrary(id: "lib-m", providerID: "jellyfin:srv", title: "Movies", kind: .movies),
                    MediaLibrary(id: "lib-t", providerID: "jellyfin:srv", title: "TV Shows", kind: .shows),
                    MediaLibrary(id: "lib-x", providerID: "jellyfin:srv", title: "Home Videos", kind: .mixed)]

        let jf = sections([("jellyfin:srv", "jellyfin-test", libs)]).first { $0.title == "jellyfin-test" }

        XCTAssertEqual(jf?.items.map(\.title), ["Movies", "TV Shows", "Home Videos"])
        XCTAssertEqual(jf?.items.map(\.icon), ["film.fill", "tv.fill", "folder.fill"])
        XCTAssertEqual(jf?.items.first?.tab, .providerLibrary(providerID: "jellyfin:srv", libraryID: "lib-m"))
    }

    func test_eachServer_getsItsOwnSection_inOrder_andEmptyOnesAreDropped() {
        let office = [MediaLibrary(id: "1", providerID: "jellyfin:office", title: "Movies", kind: .movies)]
        let jf = [MediaLibrary(id: "lib-m", providerID: "jellyfin:srv", title: "Movies", kind: .movies)]

        let titles = sections([("jellyfin:office", "Office", office), ("jellyfin:empty", "Empty", []),
                               ("jellyfin:srv", "jellyfin-test", jf)]).compactMap(\.title)

        XCTAssertEqual(titles, ["Office", "jellyfin-test"])
    }

    // MARK: Library order across servers

    func test_groupedByServer_eachServerUnderItsName_noBadges() {
        let sections = middle([SidebarLibrary(movies, serverName: "Angel"),
                               SidebarLibrary(shows, serverName: "Angel"),
                               SidebarLibrary(testMovies, serverName: "Test Server")])
        XCTAssertEqual(sections.map(\.title), ["Angel", "Test Server"])
        XCTAssertTrue(sections.flatMap(\.items).allSatisfy { $0.badge == nil })
    }

    func test_anotherServerFirst_stillGrouped_headsInThatOrder() {
        let sections = middle([SidebarLibrary(testMovies, serverName: "Test Server"),
                               SidebarLibrary(movies, serverName: "Angel")])
        XCTAssertEqual(sections.map(\.title), ["Test Server", "Angel"])
    }

    func test_mixedServers_oneHeaderlessSection_eachRowBadged() {
        let sections = middle([SidebarLibrary(movies, serverName: "Angel"),
                               SidebarLibrary(testMovies, serverName: "Test Server"),
                               SidebarLibrary(shows, serverName: "Angel")])
        XCTAssertEqual(sections.map(\.title), [nil])
        XCTAssertEqual(sections.first?.items.map(\.badge), ["Angel", "Test Server", "Angel"])
    }

    func test_profileHeader_isItsOwnFirstSection_withFirstNameAndAvatar() {
        let avatar = URL(string: "https://media.example.com/Users/abc/Images/Primary")
        let all = ShellSidebarModel.sections(
            libraries: [], liveTVSources: [], combineLiveTV: true,
            profileName: "William Gurley", profileAvatar: avatar)

        XCTAssertEqual(all[0].items.map(\.tab), [.account])
        XCTAssertEqual(all[0].items.first?.title, "William")
        XCTAssertEqual(all[0].items.first?.avatarURL, avatar)
        XCTAssertEqual(all[1].items.map(\.tab), [.search, .home])
    }

    func test_profileHeader_canSwitchProfile_followsTheArgument() {
        func header(_ canSwitch: Bool) -> ShellSidebarItem? {
            ShellSidebarModel.sections(
                libraries: [], liveTVSources: [], combineLiveTV: true,
                profileName: "Bain",
                canSwitchProfile: canSwitch)[0].items.first
        }
        XCTAssertEqual(header(true)?.canSwitchProfile, true)
        XCTAssertEqual(header(false)?.canSwitchProfile, false)
        XCTAssertEqual(sections([])[0].items.first?.canSwitchProfile, false)
    }

    func test_nowPlaying_joinsTheProfileSlot_withoutAddingARowOrASection() {
        func build(_ playing: SidebarNowPlaying?) -> [ShellSidebarSection] {
            ShellSidebarModel.sections(
                libraries: [], liveTVSources: [], combineLiveTV: true,
                profileName: "Bain", nowPlaying: playing)
        }
        let track = SidebarNowPlaying(title: "Nightcall", artist: "Kavinsky", isPlaying: true)
        let with = build(track)
        let without = build(nil)

        XCTAssertEqual(with[0].items.map(\.tab), [.account, .nowPlaying])
        XCTAssertEqual(with[0].items[1].title, "Nightcall \u{00B7} Kavinsky")
        XCTAssertEqual(with[0].items[1].nowPlaying, track)
        XCTAssertEqual(Array(with.dropFirst()), Array(without.dropFirst()))
        XCTAssertEqual(without[0].items.map(\.tab), [.account])
    }

    func test_nowPlaying_lineWithoutArtist_isTheTitle() {
        XCTAssertEqual(SidebarNowPlaying(title: "Intro", artist: nil, isPlaying: false).line, "Intro")
        XCTAssertEqual(SidebarNowPlaying(title: "Intro", artist: "", isPlaying: false).line, "Intro")
    }

    func test_firstName() {
        XCTAssertEqual(ShellSidebarModel.firstName(of: "William Gurley"), "William")
        XCTAssertEqual(ShellSidebarModel.firstName(of: "  Mary  Ann\tSmith"), "Mary")
        XCTAssertEqual(ShellSidebarModel.firstName(of: "katmgurley"), "katmgurley")
        XCTAssertEqual(ShellSidebarModel.firstName(of: "l984_451"), "l984_451")
        XCTAssertEqual(ShellSidebarModel.firstName(of: "Account"), "Account")
        XCTAssertEqual(ShellSidebarModel.firstName(of: ""), "")
    }

    func test_noJellyfin_noJellyfinSection() {
        XCTAssertEqual(sections([]).map(\.title), [nil, nil, nil])
    }

    func test_jellyfinSectionSitsBeforeSettings() {
        let libs = [MediaLibrary(id: "lib-m", providerID: "jellyfin:srv", title: "Movies", kind: .movies)]
        XCTAssertEqual(sections([("jellyfin:srv", "jellyfin-test", libs)]).map(\.title),
                       [nil, nil, "jellyfin-test", nil])
    }

    func test_upwardRun_stopsAtHomeAndSearch_onlyWhenTheGestureAlreadyMoved() {
        func stops(_ from: SidebarTab, _ to: SidebarTab, moved: Bool, up: Bool = true) -> Bool {
            ShellSidebarModel.stopsUpwardRun(from: from, to: to, headingUp: up, gestureAlreadyMoved: moved)
        }
        XCTAssertTrue(stops(.home, .search, moved: true))
        XCTAssertTrue(stops(.search, .account, moved: true))
        XCTAssertFalse(stops(.home, .search, moved: false), "a fresh press always moves")
        XCTAssertFalse(stops(.favorites, .home, moved: true), "the run reaches Home")
        XCTAssertFalse(stops(.home, .favorites, moved: true, up: false), "Down never stops")
    }

    func test_gestureCounter_heldArrowIsOneGesture() {
        let press = NSObject(), next = NSObject()
        var counter = RemoteGestureCounter()
        counter.observe(arrowBegan: press, arrowFinished: false, touchBegan: false)
        counter.observe(arrowBegan: press, arrowFinished: false, touchBegan: false)
        XCTAssertEqual(counter.count, 1, "a repeated .began of the held press is the same gesture")
        counter.observe(arrowBegan: nil, arrowFinished: true, touchBegan: false)
        counter.observe(arrowBegan: press, arrowFinished: false, touchBegan: false)
        XCTAssertEqual(counter.count, 2, "a reused press object after release is a new gesture")
        counter.observe(arrowBegan: next, arrowFinished: false, touchBegan: false)
        counter.observe(arrowBegan: nil, arrowFinished: false, touchBegan: true)
        XCTAssertEqual(counter.count, 4)
    }
}
