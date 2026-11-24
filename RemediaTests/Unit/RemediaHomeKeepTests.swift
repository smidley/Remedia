// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
@testable import Remedia

/// Home paints at once from a copy kept on the Apple TV. With the server down at a start, Home
/// keeps last time's rows.
///
/// Every store here is the test's own and keeps its copies in a folder of the test's own: a
/// test run keeps nothing of its own accord. A server is a stand-in that answers at once, or
/// holds its answer until the test lets it go.
@MainActor
final class RemediaHomeKeepTests: XCTestCase {
    private nonisolated static let serverID = "keep-test"
    private nonisolated static let providerID = "jellyfin:keep-test"
    private let u1 = RemediaHomeKeep.Who(provider: "jellyfin:keep-test", user: "u1")
    private let u2 = RemediaHomeKeep.Who(provider: "jellyfin:keep-test", user: "u2")
    private let continueWatching = "jellyfin:keep-test|continueWatching"
    private let recentlyAdded = "jellyfin:keep-test|films.recentlyAdded"
    private var folder: URL!
    private var savedAccount: Data?
    private var held: [Held] = []

    override func setUp() async throws {
        try await super.setUp()
        savedAccount = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("RemediaHomeKeepTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        // A server still holding its answer would hold a task of the test's past its end.
        held.forEach { $0.release() }
        MediaProviderRegistry.shared.unregister(providerID: Self.providerID)
        // The app's own store and its keep, as a test run has them.
        let keep = ServerDataStore.shared.remediaKeep, defaults = RemediaHomeKeep()
        keep.folder = defaults.folder
        keep.watching = defaults.watching
        keep.staying = defaults.staying
        ServerDataStore.shared.remediaForget()
        // A reload saves whoever is signed in, as the app does.
        RemediaProfiles.forgetAll()
        if let savedAccount {
            UserDefaults.standard.set(savedAccount, forKey: JellyfinSession.accountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        }
        try? FileManager.default.removeItem(at: folder)
        try await super.tearDown()
    }

    // MARK: - Stand-ins

    /// A server's answer that waits until the test lets it go.
    private final class Held: @unchecked Sendable {
        private let lock = NSLock()
        private var open = false
        func wait() async throws {
            while !lock.withLock({ open }) { try await Task.sleep(for: .milliseconds(10)) }
        }
        func release() { lock.withLock { open = true } }
    }

    private func film(_ id: String) -> MediaItem {
        JellyfinFixtures.mediaItem(id, kind: .movie, providerID: Self.providerID)
    }

    /// The server as `user` reads it: a film library with `new` in its Recently Added row, and
    /// `inProgress` in Continue Watching. `holding`: it holds every Recently Added row.
    private func server(user: String = "u1", new: [String] = ["dune"], inProgress: [String] = ["heat"],
                        holding: Bool = false) -> StubMediaProvider {
        let server = StubMediaProvider(id: Self.providerID, kind: .jellyfin)
        server.accountIDValue = user
        server.libraryList = [MediaLibrary(id: "films", providerID: Self.providerID, title: "Films", kind: .movies)]
        server.hubsByLibrary = ["films": [MediaHub(id: "films.recentlyAdded", providerID: Self.providerID,
                                                   title: "Recently Added in Films", style: .shelf, items: new.map(film))]]
        server.continueWatchingItems = inProgress.map(film)
        if holding {
            let gate = Held()
            held.append(gate)
            server.hubsGate = { try await gate.wait() }
        }
        return server
    }

    /// A store of the test's own, keeping its copies in the test's folder, as `who`.
    private func store(watching who: RemediaHomeKeep.Who?) -> ServerDataStore {
        let store = ServerDataStore(observesRefresh: false)
        store.remediaKeep.folder = folder
        store.remediaKeep.watching = { who }
        let staying: Set<RemediaHomeKeep.Who> = [u1, u2]
        store.remediaKeep.staying = { staying }
        return store
    }

    private func account(_ user: String) -> JellyfinSession.Account {
        JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: Self.serverID,
                                serverName: "Den", userID: user, userName: "name-\(user)")
    }

    /// The app's sign-in, as a launch finds it.
    private func signIn(_ user: String) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(account(user)), forKey: JellyfinSession.accountKey)
    }

    private func file(of who: RemediaHomeKeep.Who) -> URL {
        folder.appendingPathComponent(RemediaHomeKeep.fileName(of: who))
    }

    private func exists(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }

    /// When `file` was last written: a write replaces the file whole (`.atomic`).
    private func modified(_ file: URL) throws -> Date? {
        try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
    }

    /// What a read of `server` as `who` leaves on disk.
    private func kept(_ server: StubMediaProvider, for who: RemediaHomeKeep.Who) async {
        let first = store(watching: who)
        await first.load(from: server)
        await eventually("premise: the read as \(who.user) is kept") { exists(file(of: who)) }
    }

    /// The app started again as `user`, with `server` the server it reads: the sign-in is stored
    /// and the server registered, as at a launch, and a store of the test's own reads the servers.
    private func started(as user: String, reading server: StubMediaProvider, watching who: RemediaHomeKeep.Who?) throws -> ServerDataStore {
        try signIn(user)
        MediaProviderRegistry.shared.register(server)
        let next = store(watching: who)
        next.reload()
        return next
    }

    private func titles(_ store: ServerDataStore) -> [[String]] {
        store.homeRows.map { $0.items.map(\.title) }
    }

    /// Waits by the clock: a copy is read and written on threads of its own.
    private func eventually(_ what: String, within seconds: Double = 5, _ holds: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !holds(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(holds(), what)
    }

    /// Holds for `seconds`, looked at every few milliseconds.
    private func stays(_ what: String, for seconds: Double = 0.3, _ holds: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            guard holds() else { return XCTFail(what) }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: - Drawn at the next start

    func test_aServerReadOnce_isDrawnAtTheNextStart_beforeItAnswers() async throws {
        await kept(server(), for: u1)

        // The next start: the server is slow, and has a new film.
        let slow = server(new: ["arrival", "dune"], holding: true)
        let next = try started(as: "u1", reading: slow, watching: u1)

        await eventually("Home is drawn from the copy before the server answers") { !next.homeRows.isEmpty }
        XCTAssertEqual(next.homeRows.map(\.id), [continueWatching, recentlyAdded])
        XCTAssertEqual(titles(next), [["heat"], ["dune"]], "last time's titles, in last time's rows")
        XCTAssertEqual(next.homeRows.map(\.isContinueWatching), [true, false])
        XCTAssertEqual(next.libraries.map(\.id), ["films"], "and the sidebar's libraries")
        XCTAssertEqual(next.libraries.map(\.kind), [.movies])
        XCTAssertTrue(next.isLoading, "while the server is still read")

        held.forEach { $0.release() }
        await eventually("the server's answer replaces the copy") { titles(next) == [["heat"], ["arrival", "dune"]] }
        await eventually("and the read ends") { !next.isLoading }
    }

    func test_aServerThatCannotBeReachedAtAStart_leavesItsKeptRowsUp() async throws {
        await kept(server(), for: u1)

        let away = server()
        away.librariesError = MediaProviderError.unreachable
        let next = try started(as: "u1", reading: away, watching: u1)

        await eventually("the copy is drawn and the read has ended") { !next.homeRows.isEmpty && !next.isLoading }
        await stays("Home keeps last time's rows") {
            next.homeRows.map(\.id) == [continueWatching, recentlyAdded] && next.libraries.map(\.id) == ["films"]
        }
    }

    func test_aReadThatFailsInPart_keepsTheCopysRows_onScreenAndForTheNextStart() async throws {
        await kept(server(), for: u1)
        let lastTime = try modified(file(of: u1))

        // The next start: Continue Watching and the film library's row both fail, after a wait.
        let partly = server(holding: true)
        partly.continueWatchingError = MediaProviderError.unreachable
        partly.failingHubLibraries = ["films"]
        let next = try started(as: "u1", reading: partly, watching: u1)
        await eventually("premise: the copy is drawn") { !next.homeRows.isEmpty }

        held.forEach { $0.release() }
        await eventually("premise: the read has ended") { !next.isLoading }
        XCTAssertEqual(next.homeRows.map(\.id), [continueWatching, recentlyAdded],
                       "a row the server could not give stays as the copy had it, as a read that fails in part keeps what was there")
        XCTAssertEqual(titles(next), [["heat"], ["dune"]])
        await eventually("premise: the read is kept") { (try? modified(file(of: u1))) != lastTime }
        let onDisk = try JSONDecoder().decode(RemediaHomeKeep.Kept.self, from: Data(contentsOf: file(of: u1)))
        XCTAssertEqual(onDisk.rows.map(\.id), [continueWatching, recentlyAdded], "and the copy for the next start keeps them")
    }

    func test_oneUsersCopy_isNotDrawnForAnother() async throws {
        await kept(server(user: "u1", new: ["dune"]), for: u1)

        // u2 has no copy: nothing of u1's is drawn while u2's server is read.
        let theirs = server(user: "u2", new: ["bluey"], inProgress: ["paddington"], holding: true)
        var next = try started(as: "u2", reading: theirs, watching: u2)
        await stays("u1's rows are never drawn for u2") { next.homeRows.isEmpty }

        // u2's read is kept, and a later start as u2 draws u2's own rows.
        held.forEach { $0.release() }
        await eventually("premise: u2's read is kept") { exists(file(of: u2)) }
        next = try started(as: "u2", reading: server(user: "u2", holding: true), watching: u2)
        await eventually("u2's own copy is drawn") { !next.homeRows.isEmpty }
        XCTAssertEqual(titles(next), [["paddington"], ["bluey"]])
    }

    func test_copiesOfUsersNoLongerSaved_orOfNoSignIn_areDeleted() async throws {
        await kept(server(user: "u1"), for: u1)
        await kept(server(user: "u2"), for: u2)

        let next = try started(as: "u1", reading: server(user: "u1"), watching: u1)
        next.remediaKeep.staying = { [self.u1] }
        next.reload()
        await eventually("u2's copy goes once u2 is no longer saved") { !exists(file(of: u2)) }
        XCTAssertTrue(exists(file(of: u1)), "u1's copy stays")

        // Signed out of the server: the app's own rule keeps nobody's copy.
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        next.remediaKeep.watching = RemediaHomeKeep().watching
        next.remediaKeep.staying = RemediaHomeKeep().staying
        next.reload()
        await eventually("no copy stays") { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? ["?"]).isEmpty }
    }

    func test_aCopyThatCannotBeRead_drawsNothing_andTheReadGoesOn() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not a copy".utf8).write(to: file(of: u1))

        let slow = server(holding: true)
        let next = try started(as: "u1", reading: slow, watching: u1)
        await stays("nothing is drawn of a copy that cannot be read") { next.homeRows.isEmpty && next.isLoading }

        held.forEach { $0.release() }
        await eventually("the server's read fills Home, as it does today") { titles(next) == [["heat"], ["dune"]] }
        await eventually("and is kept in its place") { (try? Data(contentsOf: file(of: u1))) != Data("not a copy".utf8) }
    }

    func test_aDrawnCopy_isOneLineOfTheLog_withACountAndNoTitle() async throws {
        await kept(server(), for: u1)
        var lines: [String] = []

        let next = try started(as: "u1", reading: server(holding: true), watching: u1)
        next.remediaKeep.note = { lines.append($0) }
        await eventually("premise: the copy is drawn") { !next.homeRows.isEmpty }
        // The servers read again while the copy is up: drawn once, said once.
        next.reload()
        try await Task.sleep(for: .milliseconds(300))

        XCTAssertEqual(lines.count, 1, "one line: \(lines)")
        let line = try XCTUnwrap(lines.first)
        XCTAssertTrue(line.contains("2 rows"), line)
        for word in ["heat", "dune", "Films", "u1", "name-u1", "keep-test", "Den"] {
            XCTAssertFalse(line.contains(word), "the line names no title, library, user or server: \(line)")
        }
    }

    func test_aCopy_isNotDrawnOverRowsTheServerHasGiven() async throws {
        let next = store(watching: u1)
        await next.load(from: server(new: ["arrival"]))
        let lastTime = CachedHomeHub(id: recentlyAdded, title: "Recently Added in Films", isContinueWatching: false, hubKey: nil,
                                     hubIdentifier: recentlyAdded, totalSize: nil, items: [film("dune")])

        XCTAssertFalse(next.remediaDraw(RemediaHomeKeep.Kept(libraries: [], rows: [lastTime]), of: Self.providerID),
                       "a copy read after the server answered is not drawn")
        XCTAssertEqual(titles(next), [["heat"], ["arrival"]], "the server's rows stay")
    }

    func test_aReadAsAnotherUser_isNotKeptForWhoeverIsWatching() async throws {
        // A read that set out as u2 and ended after a switch to u1.
        let next = store(watching: u1)
        await next.load(from: server(user: "u2"))
        try await Task.sleep(for: .milliseconds(300))

        XCTAssertFalse(exists(file(of: u1)), "u2's rows are never kept under u1's name")
        XCTAssertFalse(exists(file(of: u2)), "nor kept for u2, who is not watching")
    }

    func test_aTestRun_keepsNothing_unlessATestGivesTheKeepAFolder() async throws {
        XCTAssertNil(RemediaHomeKeep().folder, "a test run keeps nothing of its own accord")
        let caches = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        let appsOwn = try XCTUnwrap(RemediaHomeKeep.folder(testRun: false))
        XCTAssertEqual(appsOwn, caches.appendingPathComponent("RemediaHome", isDirectory: true),
                       "the app's copies are in its caches, which no sent log or iCloud reads")

        let store = ServerDataStore(observesRefresh: false)
        let who = u1
        store.remediaKeep.watching = { who }
        await store.load(from: server())
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(exists(appsOwn.appendingPathComponent(RemediaHomeKeep.fileName(of: u1))))
    }

    // MARK: - Profiles

    func test_aProfileWithLimits_hasNoCopy_andWaitsForTheServer() async throws {
        // A parent with no limits and a child with a rating limit, on one server.
        let parent = RemediaProfiles.Profile(account: account("u1"), limits: .none)
        let child = RemediaProfiles.Profile(account: account("u2"), limits: RemediaProfileLimits(maxScore: 10, isRead: true))
        UserDefaults.standard.set(try JSONEncoder().encode([parent, child]), forKey: RemediaProfiles.key)
        // A copy of the child's from before its limit was set, and the parent's.
        await kept(server(user: "u2"), for: u2)
        await kept(server(user: "u1"), for: u1)

        // The child is watching. The app's own rules, as the keep has them.
        try signIn("u2")
        XCTAssertNil(RemediaHomeKeep().watching(), "a profile with limits is drawn no copy and keeps none")
        XCTAssertEqual(RemediaHomeKeep().staying(), [u1], "only the saved users with no limits keep theirs")
        let next = ServerDataStore(observesRefresh: false)
        next.remediaKeep.folder = folder
        MediaProviderRegistry.shared.register(server(user: "u2", holding: true))
        next.reload()

        await eventually("the child's old copy goes") { !exists(file(of: u2)) }
        XCTAssertTrue(exists(file(of: u1)), "the parent's stays")
        await stays("Home waits for the server: a limit tightened since would be shown out of date") { next.homeRows.isEmpty }
        held.forEach { $0.release() }
        await eventually("the server's read fills Home") { !next.homeRows.isEmpty }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(exists(file(of: u2)), "and the child's read is not kept")
    }

    /// A parent and a child, as last read with no limits, and the child watching: the app as it
    /// starts, with the child's copy drawn while `server` is read.
    private func childDrawn(reading server: StubMediaProvider) async throws -> ServerDataStore {
        let parent = RemediaProfiles.Profile(account: account("u1"), limits: .none)
        let child = RemediaProfiles.Profile(account: account("u2"), limits: .none)
        UserDefaults.standard.set(try JSONEncoder().encode([parent, child]), forKey: RemediaProfiles.key)
        await kept(self.server(user: "u2"), for: u2)
        try signIn("u2")
        let next = ServerDataStore(observesRefresh: false)
        next.remediaKeep.folder = folder
        MediaProviderRegistry.shared.register(server)
        next.reload()
        await eventually("premise: the child's copy is drawn") { titles(next) == [["heat"], ["dune"]] }
        return next
    }

    /// The server has since given the child a rating limit, which the app reads as it starts
    /// (`RemediaProfiles.refreshActive`) and saves, which says so.
    private func childGivenALimit() throws {
        let parent = RemediaProfiles.Profile(account: account("u1"), limits: .none)
        let child = RemediaProfiles.Profile(account: account("u2"), limits: RemediaProfileLimits(maxScore: 10, isRead: true))
        UserDefaults.standard.set(try JSONEncoder().encode([parent, child]), forKey: RemediaProfiles.key)
        NotificationCenter.default.post(name: RemediaProfiles.changedNotification, object: nil)
    }

    func test_aCopyDrawnForAUserTheServerHasSinceGivenLimits_isTakenDown() async throws {
        let next = try await childDrawn(reading: server(user: "u2", new: ["bluey"], holding: true))

        try childGivenALimit()
        await eventually("the copy goes: the child waits for the server, as a profile with limits does") { next.homeRows.isEmpty }
        XCTAssertTrue(next.libraries.isEmpty, "the copy's libraries go with it")
        XCTAssertTrue(next.isLoading, "premise: the server is still read")

        held.forEach { $0.release() }
        await eventually("the server's read, asked as the child, fills Home") { titles(next) == [["heat"], ["bluey"]] }
    }

    func test_aCopy_staysUp_whenTheSavedUsersAreSaidAgainAsTheyWere() async throws {
        let next = try await childDrawn(reading: server(user: "u2", new: ["bluey"], holding: true))

        // What the app does as it reads the limits of whoever is watching, and finds them unchanged.
        NotificationCenter.default.post(name: RemediaProfiles.changedNotification, object: nil)
        await stays("the copy stays up while the server is read") { titles(next) == [["heat"], ["dune"]] }
    }

    func test_rowsTheServerGave_stay_whenTheUserIsGivenLimitsAfterThem() async throws {
        let next = try await childDrawn(reading: server(user: "u2", new: ["bluey"], holding: true))
        held.forEach { $0.release() }
        await eventually("premise: the server's rows replace the copy") { titles(next) == [["heat"], ["bluey"]] }

        try childGivenALimit()
        await stays("rows the server gave as the child are the child's own") { titles(next) == [["heat"], ["bluey"]] }
    }

    func test_aCopyBeingReadWhenItsUserIsLeft_isNotDrawn() async throws {
        await kept(server(), for: u1)
        let shared = ServerDataStore.shared
        shared.remediaKeep.folder = folder
        let who = u1
        shared.remediaKeep.watching = { who }
        shared.remediaKeep.staying = { [who] }
        shared.remediaForget()

        shared.remediaKeep.drawKept(of: [Self.providerID], into: shared)
        // A switch of profile leaves the user in the same turn, before the copy has been read.
        RemediaProfileGate.emptyWhatTheUserLeft()

        await stays("the user before's copy is never drawn") { shared.homeRows.isEmpty }
    }

    func test_whosWatching_comesDownOnceTheUsersHomeHasRows_keptOrFresh() async throws {
        let shared = ServerDataStore.shared
        shared.remediaForget()
        let slow = server(holding: true)
        let reading = Task { await shared.load(from: slow) }
        await eventually("premise: the server is being read") { shared.isLoading }
        let gate = RemediaProfileGate()
        XCTAssertFalse(gate.loaded(), "no rows yet: the screen waits")

        let row = CachedHomeHub(id: continueWatching, title: "Continue Watching", isContinueWatching: true, hubKey: nil,
                                hubIdentifier: continueWatching, totalSize: nil, items: [film("heat")])
        shared.remediaDraw(RemediaHomeKeep.Kept(libraries: [], rows: [row]), of: Self.providerID)

        XCTAssertTrue(shared.isLoading, "premise: the server is still being read")
        XCTAssertTrue(gate.loaded(), "Home has the copy's rows: the screen comes down")
        held.forEach { $0.release() }
        await reading.value
    }
}
