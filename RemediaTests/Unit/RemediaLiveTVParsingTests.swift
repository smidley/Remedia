// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLiveTVParsingTests.swift
//  Remedia
//
//  Live TV's guides and playlists are read off Swift's pool, and a load the background preload
//  started asks its sources at the preload's priority.
//
//  The tests sign in to nothing and ask no network: their documents are made here, and the
//  store's source is a stand-in inside this file.
//

import XCTest
import os
@testable import Remedia

@MainActor
final class RemediaLiveTVParsingTests: XCTestCase {

    // MARK: - Read off the pool

    /// Guides are read on Live TV's own reading queue: held, it holds every read, more of them than Swift's pool has
    /// threads, and a task let in after them still runs, since a read that waits holds no thread of the pool. Read
    /// inside the parser's own actor, as before, each guide was read at once on a thread of the pool, for as long as
    /// the document took: on an Apple TV, three sources at a start were all its threads.
    func test_guidesAreReadOnTheirOwnQueue_andHoldNoThreadOfSwiftsPoolWhileTheyWait() async throws {
        let guide = Data(Self.guide.utf8)
        let read = try await readWithTheQueueHeld { try await XMLTVParser().parse(data: guide).programs.count }
        XCTAssertEqual(Set(read), [2], "every guide is read whole once the queue goes on")
    }

    /// The same for playlists.
    func test_playlistsAreReadOnTheirOwnQueue_andHoldNoThreadOfSwiftsPoolWhileTheyWait() async throws {
        let read = try await readWithTheQueueHeld { try await M3UParser().parse(content: Self.playlist).count }
        XCTAssertEqual(Set(read), [3], "every playlist is read whole once the queue goes on")
    }

    // MARK: - The download is let go once inflated

    /// A gzipped guide's download is freed once it is inflated, before its XML is read: the bytes the network handed
    /// over are watched through a deallocator of the test's own. Held by the caller, by `parse(data:)`'s parameter or
    /// by the read's closure, as before, they lived beside the XML for the whole read.
    func test_aGzippedGuidesDownload_isLetGoOnceInflated_beforeItsXMLIsRead() async throws {
        let freed = OSAllocatedUnfairLock(initialState: false)
        let seen = OSAllocatedUnfairLock<(taken: Bool, freed: Bool)?>(initialState: nil)
        RemediaGuideDownload.whenReading = { download in seen.withLock { $0 = (download.isTaken, freed.withLock { $0 }) } }
        defer { RemediaGuideDownload.whenReading = nil }

        let result = try await XMLTVParser().parse(download: RemediaGuideDownload(Self.watchedGzip(freed)))

        XCTAssertEqual(result.programs["ch1"]?.first?.title, "Gzipped Show", "the guide is still read whole")
        let atTheRead = try XCTUnwrap(seen.withLock { $0 }, "the read was reached")
        XCTAssertTrue(atTheRead.taken, "the box holds nothing while the XML is read")
        XCTAssertTrue(atTheRead.freed, "the download's bytes are freed before the XML is read")
    }

    /// The gzip test's guide (`XMLTVParserTests.gzippedGuide`), in bytes whose freeing sets `freed`.
    private static func watchedGzip(_ freed: OSAllocatedUnfairLock<Bool>) -> Data {
        let gz = Data(base64Encoded: "H4sICM/4v2oCA2d1aWRlLnhtbABVj00OwiAQhfc9xYStqUDVxAXQhYkeQD0AKaQlKT+hpP6cXmobU2cxi3kz33vD6qftYdRxMN5xRLcEgXaNV8a1HN1v5/KIalGwNIoCgDWddE73YBRHTUeRYMoMoZev0kmrxeVtApzmHYb/JIaX2y8nRN9Gaa2GIcmYOKpItSeUHmhFcsFm6iiLPqy03VpbcEuODM3YZFI/pwhawbXzD4bn2WSKf675ITx99AGhJKqY/gAAAA==")!
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: gz.count, alignment: 1)
        gz.copyBytes(to: bytes.assumingMemoryBound(to: UInt8.self), count: gz.count)
        return Data(bytesNoCopy: bytes, count: gz.count, deallocator: .custom { pointer, _ in
            pointer.deallocate()
            freed.withLock { $0 = true }
        })
    }

    /// Starts `read` in more tasks than Swift's pool has threads, with the reading queue held, then one task more.
    /// Fails when that task does not run, a wait that holds the pool's threads, or when a read ends while the queue
    /// is held, a read made somewhere else. Then lets the queue go on, and hands back what each read returned.
    private func readWithTheQueueHeld(_ read: @escaping @Sendable () async throws -> Int,
                                      file: StaticString = #filePath, line: UInt = #line) async throws -> [Int] {
        let count = 2 * ProcessInfo.processInfo.activeProcessorCount + 2
        let ended = OSAllocatedUnfairLock(initialState: 0)
        let ran = OSAllocatedUnfairLock(initialState: false)
        RemediaParsing.queue.suspend()
        var held = true
        defer { if held { RemediaParsing.queue.resume() } }

        // At the task's priority: the pool hands its threads out in turn.
        let reads = (0..<count).map { _ in
            Task.detached(priority: .medium) {
                let result = try await read()
                ended.withLock { $0 += 1 }
                return result
            }
        }
        Task.detached(priority: .medium) { ran.withLock { $0 = true } }
        await until(10) { ran.withLock { $0 } }
        XCTAssertTrue(ran.withLock { $0 },
                      "a task let in after \(count) reads did not run: their wait holds the pool's threads",
                      file: file, line: line)
        // A read that ends now was not made on the queue. Its end is a job of its own, queued behind the task above.
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(ended.withLock { $0 }, 0, "a read ended while the reading queue was held",
                       file: file, line: line)

        RemediaParsing.queue.resume()
        held = false
        var results: [Int] = []
        for task in reads { results.append(try await task.value) }
        return results
    }

    private static let guide = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
          <channel id="a"><display-name>Alpha</display-name></channel>
          <channel id="b"><display-name>Bravo</display-name></channel>
          <programme start="20260115120000 +0000" stop="20260115130000 +0000" channel="a"><title>One</title></programme>
          <programme start="20260115120000 +0000" stop="20260115130000 +0000" channel="b"><title>Two</title></programme>
        </tv>
        """

    private static let playlist = """
        #EXTM3U
        #EXTINF:-1 tvg-id="a",Alpha
        http://127.0.0.1:9/a
        #EXTINF:-1 tvg-id="b",Bravo
        http://127.0.0.1:9/b
        #EXTINF:-1 tvg-id="c",Charlie
        http://127.0.0.1:9/c
        """

    /// What a read leaves to be freed is freed as it ends. The preload queues every source's guide at once, and a
    /// guide's parser leaves a great many small objects to be freed: with no pool of their own around each read, they
    /// were all held until the queue had read the last guide queued.
    func test_whatAReadLeavesToBeFreed_isFreedAsItEnds_notOnceTheQueueHasReadEveryGuide() async throws {
        let watch = LeftoverWatch()
        let freed = OSAllocatedUnfairLock<Bool?>(initialState: nil)
        _ = try await RemediaParsing.run {
            let leftover = NSObject()
            watch.leftover = leftover
            _ = Unmanaged.passRetained(leftover).autorelease()
            // Queued while this read runs, so the queue goes on to it straight after.
            RemediaParsing.queue.async { freed.withLock { $0 = watch.leftover == nil } }
            return 0
        }
        await until { freed.withLock { $0 } != nil }
        XCTAssertEqual(freed.withLock { $0 }, true, "what a read left to be freed was still held by the next read")
    }

    private final class LeftoverWatch: @unchecked Sendable {
        weak var leftover: NSObject?
    }

    // MARK: - The preload's priority

    /// A read runs at the priority of the task that asked for it, and at utility, the queue's own, at the least. A
    /// visit's read is not held at utility, and the background preload's read is no lower than utility, since a visit
    /// that then joins its load raises the task that asked and not a read already on the queue.
    func test_aRead_runsAtThePriorityOfTheTaskThatAskedForIt_andAtUtilityAtTheLeast() async {
        let seen = OSAllocatedUnfairLock(initialState: [UInt8: UInt32]())
        for priority in [TaskPriority.userInitiated, .medium, .background] {
            Task.detached(priority: priority) {
                let qos = (try? await RemediaParsing.run { qos_class_self().rawValue }) ?? 0
                seen.withLock { $0[priority.rawValue] = qos }
            }
        }
        await until { seen.withLock { $0.count } == 3 }
        let qos = seen.withLock { $0 }
        XCTAssertEqual(qos[TaskPriority.userInitiated.rawValue], QOS_CLASS_USER_INITIATED.rawValue, "a visit's read")
        XCTAssertEqual(qos[TaskPriority.medium.rawValue], QOS_CLASS_DEFAULT.rawValue, "a read at the default")
        XCTAssertEqual(qos[TaskPriority.background.rawValue], QOS_CLASS_UTILITY.rawValue, "the background preload's read")
    }

    /// The background preload starts its loads at background priority, two seconds into a start, while Home loads.
    /// A channel load it starts asks the sources at that priority. Before, the store's loads ran detached with no
    /// priority of their own: at the default, whoever had started them.
    func test_aChannelLoadStartedInTheBackground_asksItsSourcesInTheBackground() async {
        let source = PriorityNote()
        install(source)
        let load = Task(priority: .background) { await LiveTVDataStore.shared.loadChannels() }
        await until { source.priority(of: .channels) != nil }
        XCTAssertEqual(source.priority(of: .channels), .background)
        await load.value
    }

    /// The same for a load of the guide, which the preload starts once the channels are in.
    func test_aGuideLoadStartedInTheBackground_asksItsSourcesInTheBackground() async {
        let source = PriorityNote()
        install(source)
        await LiveTVDataStore.shared.loadChannels()
        XCTAssertTrue(LiveTVDataStore.shared.channels.contains { $0.sourceId == source.sourceId },
                      "premise: the stand-in's channel is in the store, or the guide is not asked for")
        let load = Task(priority: .background) { await LiveTVDataStore.shared.loadEPG(startDate: Date(), hours: 6) }
        await until { source.priority(of: .guide) != nil }
        XCTAssertEqual(source.priority(of: .guide), .background)
        await load.value
    }

    /// A load the preload started in the background is raised to the priority of whoever then waits for it. A visit to
    /// Live TV that arrives while it is out joins it, and is not held to the preload's pace. Waiting for a task raises it
    /// with its child tasks, which is what asks the sources: a load that asked them in a task of its own would not be.
    func test_aLoadStartedInTheBackground_isRaisedForAVisitThatJoinsIt() async {
        let source = PriorityNote(holding: true)
        install(source)
        let preload = Task(priority: .background) { await LiveTVDataStore.shared.loadChannels() }
        await until { source.priority(of: .channels) != nil }
        XCTAssertEqual(source.priority(of: .channels), .background, "premise: the preload's load asks in the background")
        let visit = Task(priority: .userInitiated) { await LiveTVDataStore.shared.loadChannels() }
        await until { source.priority(of: .channelsOnceRaised) != nil }
        XCTAssertEqual(source.priority(of: .channelsOnceRaised), .userInitiated)
        await visit.value
        await preload.value
    }

    /// A Live TV source of the user's own, with one channel, that notes the priority it was last asked at. One that
    /// holds keeps its channels until it is being asked at user-initiated, ten seconds at most, and notes it again then.
    private final class PriorityNote: LiveTVProvider, @unchecked Sendable {
        enum Ask { case channels, channelsOnceRaised, guide }

        let sourceType = LiveTVSourceType.xtream
        let sourceId = "xtream:scope-priority-\(UUID().uuidString.prefix(8))"
        let displayName = "Priority"
        private let asked = OSAllocatedUnfairLock(initialState: [Ask: TaskPriority]())
        private let holds: Bool

        init(holding: Bool = false) { holds = holding }

        func priority(of ask: Ask) -> TaskPriority? { asked.withLock { $0[ask] } }
        private func note(_ ask: Ask) {
            let priority = Task.currentPriority
            asked.withLock { $0[ask] = priority }
        }

        private var channel: UnifiedChannel {
            UnifiedChannel(id: UnifiedChannel.makeId(sourceType: sourceType, sourceId: sourceId, channelId: "0"),
                           sourceType: sourceType, sourceId: sourceId, channelNumber: nil, name: "Priority 0")
        }

        var isConnected: Bool { get async { true } }
        func fetchChannels() async throws -> [UnifiedChannel] {
            note(.channels)
            if holds {
                let end = Date().addingTimeInterval(10)
                while Task.currentPriority < .userInitiated, Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
                note(.channelsOnceRaised)
            }
            return [channel]
        }
        func refreshChannels() async throws -> [UnifiedChannel] { note(.channels); return [channel] }
        func fetchEPG(for channels: [UnifiedChannel], startDate: Date,
                      endDate: Date) async throws -> [String: [UnifiedProgram]] {
            note(.guide)
            return [:]
        }
        func getCurrentProgram(for channel: UnifiedChannel) async -> UnifiedProgram? { nil }
        func buildStreamURL(for channel: UnifiedChannel) -> URL? { nil }
    }

    /// The store given the stand-in for the test, and taken from it when the test ends.
    private func install(_ source: PriorityNote) {
        LiveTVDataStore.shared.debugAddTransientSource(source)
        addTeardownBlock { @MainActor in
            await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)
            LiveTVDataStore.shared.epgIssues.removeAll { $0.sourceId == source.sourceId }
        }
    }

    /// Waits for `condition` by the clock, `seconds` at most. Never by awaiting a task, which raises its priority.
    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
    }
}
