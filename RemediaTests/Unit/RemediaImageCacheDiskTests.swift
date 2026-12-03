// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
@testable import Remedia

/// The image cache's file work is done off the actor every picture load waits on.
/// Each test holds one piece of that work where it is done, and asks the actor
/// something meanwhile: done on the actor, the work would keep the answer waiting until it is let go.
@MainActor
final class RemediaImageCacheDiskTests: XCTestCase {

    private let cache = ImageCacheManager.shared

    override func tearDown() {
        ImageCacheManager.remediaDiskWork = nil
        super.tearDown()
    }

    // MARK: - Holding a piece of work

    /// Holds the first piece of file work of `kind` (whose file passes `matching`) where it is done,
    /// until `release()`, ten seconds at most.
    private final class Hold: @unchecked Sendable {
        private let lock = NSLock()
        private let gate = DispatchSemaphore(value: 0)
        private var held = false
        var isHeld: Bool { lock.withLock { held } }

        init(_ kind: String, matching: @escaping @Sendable (URL) -> Bool = { _ in true }) {
            ImageCacheManager.remediaDiskWork = { [self] _, seen, url in
                guard seen == kind, matching(url) else { return }
                let first = lock.withLock { () -> Bool in
                    defer { held = true }
                    return !held
                }
                if first { _ = gate.wait(timeout: .now() + 10) }
            }
        }

        func release() { gate.signal() }
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }

    private func pause(_ seconds: Double) async {
        await withCheckedContinuation { (waited: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { waited.resume() }
        }
    }

    private func eventually(within seconds: Double = 10, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end { await pause(0.02) }
    }

    /// Whether the cache's actor answers within two seconds.
    private func actorAnswers() async -> Bool {
        let answered = Flag()
        Task.detached { [cache] in
            await cache.prefetch(urls: [])   // an isolated call that does nothing
            answered.set()
        }
        await eventually(within: 2) { answered.isSet }
        return answered.isSet
    }

    private func picture() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 36), format: format).pngData { context in
            UIColor.brown.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        }
    }

    private var folder: URL {
        get throws {
            try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
                .appendingPathComponent(ImageCacheManager.directoryName)
        }
    }

    // MARK: - A downloaded picture's file

    func test_aDownloadedPicture_isWrittenToDisk_offTheCachesActor() async throws {
        let pictures = try HeldPictures(picture: picture())
        pictures.release()
        let address = try await pictures.address()
        let url = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Backdrop"))
        // Remedia: the copy a full-size read asks for is the one kept.
        let file = try folder.appendingPathComponent(ImageQuality.full.requestURL(for: url).absoluteString.sha256Hash())
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let hold = Hold("file") { $0.lastPathComponent == file.lastPathComponent }

        let loaded = Task { [cache] in await cache.image(for: url, quality: .full) }
        await eventually { hold.isHeld }
        XCTAssertTrue(hold.isHeld, "premise: the picture was downloaded and its file is being written")
        let answers = await actorAnswers()
        hold.release()

        XCTAssertTrue(answers, "the cache's actor waited for a downloaded picture's file to be written")
        let image = await loaded.value
        XCTAssertEqual(image?.cgImage?.width, 64, "the picture still comes")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "and its file is kept")
    }

    // MARK: - The index

    func test_theIndex_isWrittenOffTheCachesActor() async {
        let hold = Hold("index")
        let saved = Task { [cache] in await cache.saveMetadata() }   // not awaited here: on the actor it would wait out the hold
        await eventually { hold.isHeld }
        XCTAssertTrue(hold.isHeld, "premise: the index is being written")
        let answers = await actorAnswers()
        hold.release()
        await saved.value
        XCTAssertTrue(answers, "the cache's actor waited for its index to be written")
    }

    // MARK: - At launch

    func test_atLaunch_theIndexIsRead_andTheFolderMeasured_offTheCachesActor() async {
        for kind in ["readIndex", "measure"] {
            let hold = Hold(kind)
            let launched = Task { [cache] in await cache.remediaLaunch() }
            await eventually { hold.isHeld }
            XCTAssertTrue(hold.isHeld, "premise: the launch's \(kind) is under way")
            let answers = await actorAnswers()
            hold.release()
            await launched.value
            XCTAssertTrue(answers, "the cache's actor waited for the launch's \(kind)")
        }
    }

    /// Nothing writes the index before the launch has read it. One written first would hold only this run's pictures,
    /// and the launch, reading it, would delete every other file as one the index does not hold: the whole cache.
    func test_beforeTheLaunchHasReadTheIndex_nothingWritesIt() async {
        let hold = Hold("readIndex")
        let written = Flag()
        let made = Flag()
        nonisolated(unsafe) var freshOne: ObjectIdentifier?
        let shown = ImageCacheManager.remediaDiskWork
        ImageCacheManager.remediaDiskWork = { cache, kind, url in
            if kind == "index", made.isSet, cache == freshOne { written.set() }   // the shared cache's own writes are its
            shown?(cache, kind, url)
        }
        let fresh = ImageCacheManager()   // its launch starts at once, and is held where it reads the index
        freshOne = ObjectIdentifier(fresh)
        made.set()
        await eventually { hold.isHeld }
        XCTAssertTrue(hold.isHeld, "premise: the fresh cache's launch is reading its index")

        await fresh.saveMetadata()
        await eventually(within: 2) { written.isSet }   // a write is queued: give a busy Mac its time to run it
        hold.release()

        XCTAssertFalse(written.isSet, "the index was written before the launch had read it")
    }

    /// The cache's folder is made by the launch, which runs at utility priority. On a new install, or after tvOS has
    /// emptied Caches, a picture downloaded before that is still kept on disk.
    func test_aPictureDownloadedBeforeTheLaunchHasMadeTheFolder_isStillKept() async throws {
        let pictures = try HeldPictures(picture: picture())
        pictures.release()
        let address = try await pictures.address()
        let url = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Backdrop"))
        // Remedia: the copy a full-size read asks for is the one kept.
        let file = try folder.appendingPathComponent(ImageQuality.full.requestURL(for: url).absoluteString.sha256Hash())
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let hold = Hold("readIndex")
        try? FileManager.default.removeItem(at: try folder)   // as on a new install
        let fresh = ImageCacheManager()   // its launch is held before it makes the folder
        await eventually { hold.isHeld }
        XCTAssertTrue(hold.isHeld, "premise: the fresh cache's launch has not made its folder")

        let image = await fresh.image(for: url, quality: .full)
        let kept = FileManager.default.fileExists(atPath: file.path)
        hold.release()

        XCTAssertEqual(image?.cgImage?.width, 64, "premise: the picture was downloaded")
        XCTAssertTrue(kept, "a picture downloaded before the launch had made the cache's folder was not kept")
    }

    /// A file the index does not hold is one a run left behind as it was killed, and the launch deletes
    /// it, as before. One written in the last ten minutes is kept: the launch's listing is off the actor now,
    /// and a file written meanwhile has not been recorded yet.
    func test_atLaunch_anUntrackedFile_isDeleted_onlyWhenItWasWrittenTenMinutesAgoOrMore() async throws {
        let old = try folder.appendingPathComponent("remedia-test-old-\(UUID().uuidString)")
        let young = try folder.appendingPathComponent("remedia-test-young-\(UUID().uuidString)")
        try Data("x".utf8).write(to: old)
        try Data("x".utf8).write(to: young)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: old)
            try? FileManager.default.removeItem(at: young)
        }
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-601)], ofItemAtPath: old.path)

        await cache.remediaLaunch()

        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path), "a file left by an earlier run is deleted")
        XCTAssertTrue(FileManager.default.fileExists(atPath: young.path), "a file written just now is kept")
    }
}
