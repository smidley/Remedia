// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Files the main thread used to read and decode itself. Each test asks from the main thread
// and reads the thread inside the read, through the type's test hook.

import XCTest
import os
@testable import Remedia

@MainActor
final class RemediaFileReadsOffMainTests: XCTestCase {
    private let threads = OSAllocatedUnfairLock(initialState: [Bool]())
    private var folder: URL!

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("reads-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        PlaybackHistory.remediaReads = nil
        ContentFilterSources.remediaReadsCache = nil
        ArtworkTitleCheck.remediaReads = nil
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    private func note() -> @Sendable () -> Void {
        let threads = threads
        return { let main = Thread.isMainThread; threads.withLock { $0.append(main) } }
    }

    func test_playbackHistory_readsItsFile_offTheMainThread_andKeepsWhatWasThere() {
        let file = folder.appendingPathComponent("history.json")
        let first = PlaybackHistory(file: file)
        first.begin(PlaybackSessionRecord(route: "aether"))
        first.flush()

        PlaybackHistory.remediaReads = note()
        let second = PlaybackHistory(file: file)
        second.flush()
        XCTAssertEqual(threads.withLock { $0 }, [false])
        XCTAssertEqual(second.report().count, 1)
    }

    func test_aCachedFilterList_isReadOffTheMainThread() async {
        ContentFilterSources.remediaReadsCache = note()
        _ = await ContentFilterSources.loadCachedList(key: "no-such-list-\(UUID().uuidString)")
        XCTAssertEqual(threads.withLock { $0 }, [false])
    }

    func test_aTitleCheckOnDisk_isReadOffTheMainThread() async {
        ArtworkTitleCheck.remediaReads = note()
        let key = ArtworkTitleCheck.key(still: URL(string: "https://example.invalid/\(UUID().uuidString)")!, title: "T")
        let answer = await ArtworkTitleCheck.lookUp(key)
        XCTAssertNil(answer)
        XCTAssertEqual(threads.withLock { $0 }, [false])
    }
}
