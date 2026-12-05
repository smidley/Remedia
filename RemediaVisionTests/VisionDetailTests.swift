// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

@MainActor
final class VisionDetailTests: XCTestCase {
    private let pid = "jellyfin:srv"

    private func item(_ id: String, kind: MediaKind = .movie, provider: String? = nil, ids: [String: String]? = nil) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: provider ?? pid, itemID: id), kind: kind, title: id, sortTitle: nil, overview: nil,
            year: 2020, runtime: 6000, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil,
            childProgress: nil, userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil, grandparentArtwork: nil,
            externalIDs: ids)
    }

    private func people(_ prefix: String, _ count: Int) -> [MediaPerson] {
        (0..<count).map { MediaPerson(id: "\(prefix)\($0)", name: "\(prefix)\($0)", role: nil, imageURL: nil) }
    }

    private func detail(cast: Int, directors: Int, writers: [MediaPerson] = []) -> MediaItemDetail {
        MediaItemDetail(item: item("film"), tagline: nil, genres: [], studios: [], cast: people("c", cast),
                        directors: people("d", directors), writers: writers, chapters: [], mediaSources: [],
                        trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [])
    }

    // MARK: - Title page

    func test_titlePage_foldsActionsBehindMore() {
        var facts = VisionDetailRules.Facts(kind: .movie, canPlay: true)
        facts.inProgress = true
        facts.canFavorite = true
        facts.supportsPlaylists = true
        facts.hasPlainVersions = true
        let row = VisionDetailRules.actions(facts)
        XCTAssertEqual(row.shown, [.play, .watched], "Play and Watched stay on the row")
        XCTAssertEqual(row.more, [.watchFromBeginning, .versions, .favorite, .addToPlaylist, .exploreRelated])
        // A title with nothing to fold has no More.
        let plain = VisionDetailRules.actions(VisionDetailRules.Facts(kind: .episode, canPlay: true))
        XCTAssertEqual(plain.more, [])
        // A title the library lacks offers none of them: its page has Request.
        var missing = VisionDetailRules.Facts(kind: .movie, canPlay: false)
        missing.isMetadataOnly = true
        XCTAssertEqual(VisionDetailRules.actions(missing), VisionDetailRules.Actions())
    }

    func test_castAndCrew_stopsAtTwelve_fourCrew() {
        let credits = VisionDetailRules.credits(of: detail(cast: 30, directors: 2, writers: people("w", 5)))
        XCTAssertEqual(credits.cast.count + credits.crew.count, 12)
        XCTAssertEqual(credits.crew.map(\.id), ["d0", "d1", "w0", "w1"], "four crew places, directors before writers")
        // Few cast leave their places to the crew.
        let few = VisionDetailRules.credits(of: detail(cast: 3, directors: 2, writers: people("w", 20)))
        XCTAssertEqual(few.cast.count, 3)
        XCTAssertEqual(few.crew.count, 9)
        // A director who also wrote is listed once.
        let both = VisionDetailRules.credits(of: detail(cast: 2, directors: 1, writers: people("d", 1) + people("w", 1)))
        XCTAssertEqual(both.crew.map(\.id), ["d0", "w0"])
    }

    func test_episodes_areFiveAcross_andTheNextOneIsMarked() {
        XCTAssertEqual(VisionDetailRules.episodesAcross, 5)
        let width = VisionDetailRules.episodeCardWidth(pageWidth: 1400, margin: 40, gap: 24)
        XCTAssertEqual(width * 5 + 24 * 4 + 80, 1400, accuracy: 0.5)
        let episodes = (1...4).map { number -> MediaItem in
            var episode = item("e\(number)", kind: .episode)
            episode = MediaItem(
                ref: episode.ref, kind: .episode, title: "e\(number)", sortTitle: nil, overview: nil, year: nil, runtime: 1200,
                parentRef: nil, grandparentRef: nil, episodeNumber: number, seasonNumber: 1, childProgress: nil,
                userState: MediaUserState(isPlayed: number <= 2, viewOffset: 0, isFavorite: false,
                                          lastViewedAt: Date(timeIntervalSince1970: TimeInterval(number))),
                artwork: episode.artwork, parentArtwork: nil, grandparentArtwork: nil)
            return episode
        }
        XCTAssertEqual(VisionDetailRules.nextEpisode(in: episodes)?.itemID, "e3", "the first unwatched after the last watched")
    }

    func test_cuts_playStartsTheChosenCut_fromItsOwnPoint() throws {
        func source(_ id: String, _ name: String, minutes: Double) -> MediaSource {
            MediaSource(id: id, container: "mkv", duration: minutes * 60, bitrate: nil, fileSize: nil, fileName: name,
                        versionName: name, videoResolution: "1080", videoTracks: [], audioTracks: [], subtitleTracks: [],
                        streamKind: .directPlay, streamURL: nil)
        }
        let begun = MediaUserState(isPlayed: false, viewOffset: 38 * 60, isFavorite: false, lastViewedAt: Date())
        let ranked = [source("film", "Theatrical", minutes: 117), source("dc", "Director's Cut", minutes: 141)]
        var cuts = try XCTUnwrap(RemediaCuts(ranked: ranked, states: ["film": begun, "dc": begun]))
        cuts.choose("dc")
        let resume = VisionDetailRules.playStart(cuts: cuts, fromBeginning: false)
        XCTAssertEqual(resume.sourceID, "dc")
        XCTAssertEqual(resume.offset, 38 * 60)
        XCTAssertTrue(VisionDetailRules.playStart(cuts: cuts, fromBeginning: true).fromBeginning)
        XCTAssertEqual(VisionDetailRules.cutLine(cuts.chosen), "Director's Cut · 2h 21m")
        // A server that keeps one point for the film names the cut and leaves the point to the film.
        let shared = try XCTUnwrap(RemediaCuts(ranked: ranked, states: nil))
        let start = VisionDetailRules.playStart(cuts: shared, fromBeginning: false)
        XCTAssertEqual(start.sourceID, shared.chosen.id)
        XCTAssertFalse(start.fromBeginning)
        XCTAssertNil(start.offset)
    }

    // MARK: - Seerr

    func test_seerrRequest_offeredOnlyWhenConnectedAndAllowed() {
        let missing = item("tmdb-1", provider: TMDBMediaMapper.providerID)
        XCTAssertTrue(VisionSeerrOffer.request(for: missing, connected: true, mayRequest: true))
        XCTAssertFalse(VisionSeerrOffer.request(for: missing, connected: false, mayRequest: true), "no Seerr")
        XCTAssertFalse(VisionSeerrOffer.request(for: missing, connected: true, mayRequest: false), "not allowed")
        XCTAssertFalse(VisionSeerrOffer.request(for: item("film"), connected: true, mayRequest: true), "the library has it")
        let show = item("show", kind: .show)
        XCTAssertTrue(VisionSeerrOffer.moreSeasons(for: show, connected: true, mayRequest: true, open: [3]))
        XCTAssertFalse(VisionSeerrOffer.moreSeasons(for: show, connected: true, mayRequest: true, open: []))
        XCTAssertFalse(VisionSeerrOffer.moreSeasons(for: show, connected: false, mayRequest: true, open: [3]))
        XCTAssertTrue(VisionSeerrOffer.choosesSeasons(partialRequests: true, open: [2, 3]))
        XCTAssertFalse(VisionSeerrOffer.choosesSeasons(partialRequests: true, open: [2]), "one season is no choice")
        XCTAssertFalse(VisionSeerrOffer.choosesSeasons(partialRequests: false, open: [2, 3]))
    }

    func test_seerrRequest_sendsOnlySeasonsSeerrListsAsOpen() async {
        var sent: [[Int]?] = []
        let model = VisionRequestModel(item: item("tmdb-tv-1", kind: .show, provider: TMDBMediaMapper.providerID)) { _, seasons in
            sent.append(seasons)
            return .requested
        }
        model.heard(seasons: [RemediaSeerrSeason(number: 1, episodes: 8, state: .there),
                              RemediaSeerrSeason(number: 2, episodes: 8, state: .open),
                              RemediaSeerrSeason(number: 3, episodes: 8, state: .open)], requested: false, partialRequests: true)
        await model.request([1, 3, 9])
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent.first ?? nil, [3], "a season that is there, and one Seerr does not list, are not sent")
        XCTAssertEqual(model.open, [2])
        // A failure keeps what was asked, for Try Again.
        let failing = VisionRequestModel(item: item("tmdb-tv-2", kind: .show, provider: TMDBMediaMapper.providerID)) { _, _ in .failed }
        failing.heard(seasons: [RemediaSeerrSeason(number: 1, episodes: 8, state: .open)], requested: false, partialRequests: true)
        await failing.request([1])
        XCTAssertEqual(failing.failure, .failed)
        XCTAssertEqual(failing.lastSeasons, [1])
    }

    // MARK: - Person

    func test_personPage_knownFor_leavesOutTitlesTheServersHave() async {
        struct Stub: PersonFilmographyProviding {
            let detail: PersonDetail
            let known: [FilmographyEntry]
            func load(person: MediaPerson) async throws -> PersonDetail { detail }
            func knownFor(person: MediaPerson) async -> [FilmographyEntry] { known }
        }
        let onServer = FilmographyEntry(item: item("a"), isOnServer: true, guid: "g1", tmdbId: 1)
        let elsewhere = FilmographyEntry(item: item("tmdb-b", provider: TMDBMediaMapper.providerID), isOnServer: false, guid: nil, tmdbId: 2)
        let duplicate = FilmographyEntry(item: item("tmdb-a", provider: TMDBMediaMapper.providerID), isOnServer: false, guid: nil, tmdbId: 1)
        let model = VisionPersonModel(
            person: MediaPerson(id: "p", name: "Alex", role: nil, imageURL: nil),
            provider: Stub(detail: PersonDetail(id: "p", name: "Alex", biography: nil, portraitURL: nil, movies: [onServer], shows: []),
                           known: [duplicate, elsewhere]))
        await model.load()
        XCTAssertEqual(model.elsewhere.map(\.ref.itemID), ["tmdb-b"])
    }

    // MARK: - Related map

    func test_relatedMap_tapRelatedMakesItTheMiddle() async {
        let start = item("start")
        let other = item("other")
        let model = VisionRelatedMapModel(start: start) { title in
            title.ref.itemID == "start" ? [RemediaRelatedMap.Neighbour(item: other, why: .similar)] : [RemediaRelatedMap.Neighbour(item: start, why: .similar)]
        }
        await model.refresh()
        XCTAssertEqual(model.neighbours.map(\.item.ref.itemID), ["other"])
        await model.choose(model.neighbours[0])
        XCTAssertEqual(model.middle.ref.itemID, "other", "the chosen title is the middle")
        XCTAssertEqual(model.neighbours.map(\.item.ref.itemID), ["start"])
        let wentBack = await model.back()
        XCTAssertTrue(wentBack)
        XCTAssertEqual(model.middle.ref.itemID, "start")
        let closed = await model.back()
        XCTAssertFalse(closed, "from the first the map closes")
    }
}
