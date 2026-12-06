// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI
import XCTest
@testable import Remedia_Vision

/// Search's letter emphasis, Recently Searched's remove, Who's Watching's colour wash, and Home
/// drawn at a start from a copy kept on the device, as the Apple TV has them.
@MainActor
final class VisionSmallerParityTests: XCTestCase {
    private static let providerID = "jellyfin:keep-vision"
    private let u1 = RemediaHomeKeepWho(provider: "jellyfin:keep-vision", user: "u1")
    private let u2 = RemediaHomeKeepWho(provider: "jellyfin:keep-vision", user: "u2")
    private var folder: URL!
    private var released: [Held] = []

    override func setUp() async throws {
        try await super.setUp()
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("VisionHomeKeep-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        released.forEach { $0.release() }
        MediaProviderRegistry.shared.unregister(providerID: Self.providerID)
        try? FileManager.default.removeItem(at: folder)
        try await super.tearDown()
    }

    private func item(_ id: String, kind: MediaKind = .movie, title: String? = nil) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: Self.providerID, itemID: id),
            kind: kind, title: title ?? id, sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    // MARK: - Search

    func test_anEpisodesTitle_drawsTheLettersTheQueryMatches_heavier() {
        let text = VisionSearchTitle.text("The Cold Open", matching: "cold")
        XCTAssertEqual(VisionSearchTitle.emphasized(in: text), ["Cold"])
        XCTAssertEqual(String(text.characters), "The Cold Open", "the title is drawn whole")
        XCTAssertEqual(VisionSearchTitle.emphasized(in: VisionSearchTitle.text("Pilot", matching: "cold")), [],
                       "a title the query does not match is drawn plain")
    }

    func test_aTitleTakenOutOfRecentlySearched_isGone_andTheRestKeepTheirOrder() {
        let recents = ["a", "b", "c"].map { item($0) }
        XCTAssertEqual(VisionSearchModel.removing(recents[1], from: recents).map(\.ref.itemID), ["a", "c"])
        XCTAssertEqual(VisionSearchModel.removing(recents[0], from: [recents[0]]), [], "the row goes with its last card")
    }

    // MARK: - Who's Watching

    private let copper = RemediaProfileTint.tint(hue: 15.0 / 360, colourful: 1)
    private let teal = RemediaProfileTint.tint(hue: 195.0 / 360, colourful: 1)

    private func eventually(_ what: String, within seconds: Double = 5, _ holds: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !holds(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(holds(), what)
    }

    func test_onlyTheFaceRestedOn_settlesItsColour() async throws {
        let wash = VisionProfileWash()
        wash.rest = .milliseconds(100)
        wash.rest(on: "a") { self.copper }
        wash.rest(on: "b") { self.teal }
        XCTAssertNil(wash.shown, "nothing is painted before a face has been rested on")
        await eventually("the face rested on lends its colour") { wash.shown == .init(userID: "b", colour: teal) }

        // A face only passed over paints nothing.
        wash.rest(on: "a") { self.copper }
        try await Task.sleep(for: .milliseconds(30))
        wash.left("a")
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(wash.shown, .init(userID: "b", colour: teal), "the colour that settled stays")
    }

    func test_aFaceWithNoColour_washesNothing() async {
        let wash = VisionProfileWash()
        wash.rest = .milliseconds(20)
        wash.rest(on: "a") { self.copper }
        await eventually("premise: a colour settles") { wash.shown != nil }
        wash.rest(on: "grey") { nil }
        await eventually("a picture with no colour takes the colour away") { wash.shown == nil }
    }

    func test_aFaceDrawnAsAnInitial_takesItsInitialsHue() async throws {
        let found = await VisionProfileWash.tint(of: .initial("A"), name: "Anna")
        let tint = try XCTUnwrap(found)
        XCTAssertEqual(tint.hue, RemediaProfileTint.initialHue(name: "Anna"), accuracy: 0.0001)
        XCTAssertEqual(tint.alpha, 0.85, accuracy: 0.0001, "an initial is all colour")
    }

    // MARK: - Home's kept copy

    /// A server's answer that waits until the test lets it go.
    private final class Held: @unchecked Sendable {
        private let lock = NSLock()
        private var open = false
        func wait() async throws {
            while !lock.withLock({ open }) { try await Task.sleep(for: .milliseconds(10)) }
        }
        func release() { lock.withLock { open = true } }
    }

    /// The server as `user` reads it: a film library with `new` in its Recently Added row.
    private func server(user: String = "u1", new: [String] = ["dune"], holding: Bool = false, down: Bool = false) -> StubMediaProvider {
        let server = StubMediaProvider(id: Self.providerID, kind: .jellyfin)
        server.accountIDValue = user
        server.libraryList = [MediaLibrary(id: "films", providerID: Self.providerID, title: "Films", kind: .movies)]
        server.hubsByLibrary = ["films": [MediaHub(id: "films.recentlyAdded", providerID: Self.providerID,
                                                   title: "Recently Added in Films", style: .shelf, items: new.map { item($0) })]]
        if down { server.librariesError = MediaProviderError.unreachable }
        if holding {
            let gate = Held()
            released.append(gate)
            server.hubsGate = { try await gate.wait() }
        }
        MediaProviderRegistry.shared.register(server)
        return server
    }

    private func store(watching who: @escaping @MainActor () -> RemediaHomeKeepWho?,
                       staying: Set<RemediaHomeKeepWho>? = nil) -> BrowseStore {
        let store = BrowseStore()
        let keep = RemediaHomeKeeping<HomeFeed.Kept>()
        keep.folder = folder
        keep.watching = who
        let staying = staying ?? [u1, u2]
        keep.staying = { staying }
        store.homeKeep = keep
        return store
    }

    private func file(of who: RemediaHomeKeepWho) -> URL {
        folder.appendingPathComponent(RemediaHomeKeeping<HomeFeed.Kept>.fileName(of: who))
    }

    private func exists(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }

    private func titles(_ store: BrowseStore) -> [[String]] { store.shelves.map { $0.items.map(\.title) } }

    /// What a good read as `u1` leaves on disk.
    private func keptAsU1(new: [String] = ["dune"]) async {
        _ = server(new: new)
        let first = store(watching: { self.u1 })
        await first.refresh()
        await eventually("premise: the read is kept") { exists(file(of: u1)) }
        MediaProviderRegistry.shared.unregister(providerID: Self.providerID)
    }

    func test_aGoodRead_isKept_andTheNextStart_drawsIt_whileTheServerIsRead() async {
        await keptAsU1()
        _ = server(new: ["arrival"], holding: true)
        let next = store(watching: { self.u1 })
        var lines: [String] = []
        next.homeKeep?.note = { lines.append($0) }
        let reading = Task { await next.refresh() }

        await eventually("the copy is drawn while the server holds its answer") { titles(next) == [["dune"]] }
        XCTAssertEqual(next.libraries.map(\.title), ["Films"], "the sidebar's libraries come with it")
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines.first?.contains("1 rows") == true, lines.first ?? "")
        for word in ["dune", "Films", "u1", "keep-vision"] {
            XCTAssertFalse(lines.first?.contains(word) == true, "the line names no title, library, user or server")
        }
        released.forEach { $0.release() }
        await reading.value
        XCTAssertEqual(titles(next), [["arrival"]], "the server's read replaces the copy")
    }

    func test_aServerThatCannotBeReached_leavesTheCopyUp() async {
        await keptAsU1()
        _ = server(down: true)
        let next = store(watching: { self.u1 })
        await next.refresh()
        await eventually("the copy is drawn though the server failed") { titles(next) == [["dune"]] }
    }

    func test_aProfileWithLimits_keepsNone_andIsDrawnNone() async throws {
        await keptAsU1()
        _ = server(new: ["arrival"], holding: true)
        let limited = store(watching: { nil })
        let reading = Task { await limited.refresh() }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(titles(limited), [], "a profile with limits waits for the server")
        released.forEach { $0.release() }
        await reading.value
        try await Task.sleep(for: .milliseconds(300))
        let onDisk = try JSONDecoder().decode(HomeFeed.Kept.self, from: Data(contentsOf: file(of: u1)))
        XCTAssertEqual(onDisk.serverRows.rowsByLibrary["films"]?.first?.items.map(\.title), ["dune"],
                       "nothing of the read is kept: the copy is the one before")
    }

    func test_aUserGivenLimitsSinceTheCopyWasDrawn_hasItTakenDown() async {
        await keptAsU1()
        _ = server(new: ["arrival"], holding: true)
        var watching: RemediaHomeKeepWho? = u1
        let next = store(watching: { watching })
        let reading = Task { await next.refresh() }
        await eventually("premise: the copy is drawn") { titles(next) == [["dune"]] }

        watching = nil
        NotificationCenter.default.post(name: RemediaProfiles.changedNotification, object: nil)
        await eventually("the copy goes once the limits are read") { titles(next) == [] }
        released.forEach { $0.release() }
        await reading.value
        XCTAssertEqual(titles(next), [["arrival"]], "the server's own rows still come")
    }

    func test_aReadForTheUserBefore_landingAfterASwitch_writesNothingToTheNextUsersCopy() async throws {
        _ = server(user: "u1", holding: true)
        let next = store(watching: { self.u2 })
        let reading = Task { await next.refresh() }
        try await Task.sleep(for: .milliseconds(100))
        // A switch to u2 on the same server: the registry holds u2's provider under the same id.
        let u2sServer = StubMediaProvider(id: Self.providerID, kind: .jellyfin)
        u2sServer.accountIDValue = "u2"
        MediaProviderRegistry.shared.register(u2sServer)
        released.forEach { $0.release() }
        await reading.value
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(exists(file(of: u2)), "u1's rows are never kept under u2's name")
    }

    func test_aProfileSwitch_stopsTheCopyBeingRead() async throws {
        await keptAsU1()
        _ = server(new: ["arrival"], holding: true)
        let next = store(watching: { self.u1 })
        let reading = Task { await next.refresh() }
        while !next.isLoadingContent { await Task.yield() }
        // The rows of the user before are emptied for a switch (`VisionProfileGate`'s forgetBrowse).
        next.clearContent()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(titles(next), [], "the copy being read is not drawn once the user has switched")
        released.forEach { $0.release() }
        await reading.value
    }

    func test_copiesOfUsersNoLongerSaved_areDeleted() async throws {
        await keptAsU1()
        try FileManager.default.copyItem(at: file(of: u1), to: file(of: u2))
        _ = server()
        let next = store(watching: { self.u1 }, staying: [u1])
        await next.refresh()
        await eventually("u2 is no longer saved, and its copy goes") { !exists(file(of: u2)) }
        XCTAssertTrue(exists(file(of: u1)))
    }

    func test_aTestRun_keepsNothing_unlessATestGivesAFolder_andTheFileNameCarriesAVersion() {
        XCTAssertNil(RemediaHomeKeeping<HomeFeed.Kept>().folder, "a test run keeps nothing of its own accord")
        XCTAssertTrue(RemediaHomeKeeping<HomeFeed.Kept>.fileName(of: u1).hasSuffix("-v1.json"))
    }
}
