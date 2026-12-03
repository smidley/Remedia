// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia

/// The stores' records kept in files under Caches, not in the settings.
@MainActor
final class RemediaKeptFilesTests: XCTestCase {
    private var folder: URL!
    private var legacy: UserDefaults!
    private let suite = "RemediaKeptFilesTests"

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("RemediaKeptFilesTests-\(UUID().uuidString)")
        legacy = UserDefaults(suiteName: suite)
        legacy.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        legacy.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func test_aRecord_isReadBackAtOnce_andFromItsFileByTheNextRun() {
        let files = RemediaKeptFiles(folder: folder, legacy: legacy)
        let record = Data("tiles".utf8)
        files.set(record, forKey: "remediaGenreTiles_user_abc")
        XCTAssertEqual(files.data(forKey: "remediaGenreTiles_user_abc"), record)
        files.settle()

        let nextRun = RemediaKeptFiles(folder: folder, legacy: legacy)
        XCTAssertEqual(nextRun.data(forKey: "remediaGenreTiles_user_abc"), record)
        XCTAssertNil(legacy.object(forKey: "remediaGenreTiles_user_abc"), "nothing is written to the settings")
    }

    func test_aRecordAnOlderBuildKeptInTheSettings_isMovedToItsFile_once() {
        let record = Data("year".utf8)
        legacy.set(record, forKey: "remediaYear")
        let files = RemediaKeptFiles(folder: folder, legacy: legacy)
        XCTAssertEqual(files.data(forKey: "remediaYear"), record)
        XCTAssertNil(legacy.object(forKey: "remediaYear"), "taken out of the settings")
        files.settle()
        XCTAssertEqual(RemediaKeptFiles(folder: folder, legacy: nil).data(forKey: "remediaYear"), record)
    }

    func test_aRemovedRecord_isGone_alsoFromTheSettings() {
        legacy.set(Data("old".utf8), forKey: "remediaNetworkTiles")
        let files = RemediaKeptFiles(folder: folder, legacy: legacy)
        files.set(Data("new".utf8), forKey: "remediaNetworkTiles")
        files.removeObject(forKey: "remediaNetworkTiles")
        files.settle()
        XCTAssertNil(files.data(forKey: "remediaNetworkTiles"))
        XCTAssertNil(legacy.object(forKey: "remediaNetworkTiles"))
        XCTAssertNil(RemediaKeptFiles(folder: folder, legacy: nil).data(forKey: "remediaNetworkTiles"))
    }

    func test_aUsersRecords_goTogether_andNobodyElses() {
        let files = RemediaKeptFiles(folder: folder, legacy: legacy)
        files.set(Data("a".utf8), forKey: "remediaGenreTiles_user_abc")
        files.set(Data("b".utf8), forKey: "remediaYear_user_abc")
        files.set(Data("c".utf8), forKey: "remediaYear_user_xyz")
        files.settle()
        let laterRun = RemediaKeptFiles(folder: folder, legacy: nil)
        laterRun.removeAll(endingIn: "_user_abc")
        XCTAssertNil(laterRun.data(forKey: "remediaYear_user_abc"))
        laterRun.settle()

        let nextRun = RemediaKeptFiles(folder: folder, legacy: nil)
        XCTAssertNil(nextRun.data(forKey: "remediaGenreTiles_user_abc"))
        XCTAssertNil(nextRun.data(forKey: "remediaYear_user_abc"))
        XCTAssertEqual(nextRun.data(forKey: "remediaYear_user_xyz"), Data("c".utf8))
    }

    func test_theAppsOwnSettings_meanTheFiles_aTestsSuiteMeansItself() {
        XCTAssertTrue(RemediaKeptFiles.records(for: .standard) === RemediaKeptFiles.shared)
        XCTAssertTrue(RemediaKeptFiles.records(for: legacy) === legacy)
    }

    /// The point of it all: a store writing its record no longer tells every page that a setting changed.
    @MainActor
    func test_aStoreWritingItsRecord_postsNoSettingsChange() async {
        let key = "remediaKeptFilesTests_probe"
        defer { RemediaKeptFiles.shared.removeObject(forKey: key); RemediaKeptFiles.shared.settle() }
        var heard = 0
        let token = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in heard += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        RemediaKeptFiles.shared.set(Data(repeating: 7, count: 20_000), forKey: key)
        RemediaKeptFiles.shared.settle()
        XCTAssertEqual(heard, 0)
    }
}

/// Home's settings observer acts on a setting it reads, and on nothing else.
@MainActor
final class RemediaHomeSettingsObserverTests: XCTestCase {
    private func homeInAWindow() throws -> HomeViewController {
        let page = HomeViewController(mode: .home)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true }
        return page
    }

    /// Past the observer's 100 ms debounce, by the clock.
    private func pastTheDebounce() async {
        let until = Date().addingTimeInterval(0.5)
        while Date() < until { try? await Task.sleep(for: .milliseconds(20)) }
    }

    func test_aWriteOfAnotherKey_doesNothing_aSettingHomeReads_isFollowed() async throws {
        let unrelated = "remediaHomeObserverTests_unrelated"
        let read = "showLibraryRecentRows"
        let had = UserDefaults.standard.object(forKey: read)
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: unrelated)
            UserDefaults.standard.set(had, forKey: read)
        }
        let home = try homeInAWindow()
        await pastTheDebounce()
        let before = home.remediaSettingsPasses

        UserDefaults.standard.set(Data(repeating: 1, count: 1000), forKey: unrelated)
        await pastTheDebounce()
        XCTAssertEqual(home.remediaSettingsPasses, before, "a key Home does not read leaves the page alone")

        let on = (had as? Bool) ?? true
        UserDefaults.standard.set(!on, forKey: read)
        await pastTheDebounce()
        XCTAssertEqual(home.remediaSettingsPasses, before + 1, "a setting Home reads is followed")
    }
}
