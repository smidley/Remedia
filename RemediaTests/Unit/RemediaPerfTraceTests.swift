// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
import os
import Synchronization
@testable import Remedia

/// Each interval `PerfTrace` marks begins and ends, and says a count, a route or a kind: never a title.
@MainActor
final class RemediaPerfTraceTests: XCTestCase {

    /// What the watcher was told, in order.
    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [(PerfSignpost, Bool, String)] = []
        func add(_ name: PerfSignpost, _ begins: Bool, _ detail: String) { lock.withLock { all.append((name, begins, detail)) } }
        func of(_ name: PerfSignpost) -> [(begins: Bool, detail: String)] {
            lock.withLock { all.filter { $0.0 == name }.map { ($0.1, $0.2) } }
        }
        /// Whether `name` began and then ended at least once.
        func closed(_ name: PerfSignpost) -> Bool {
            let seen = of(name)
            guard let first = seen.firstIndex(where: \.begins) else { return false }
            return seen[first...].contains { !$0.begins }
        }
    }

    private var seen = Seen()

    override func setUp() async throws {
        let seen = Seen()
        self.seen = seen
        PerfTrace.watcher.withLock { $0 = { seen.add($0, $1, $2) } }
    }

    override func tearDown() async throws {
        PerfTrace.watcher.withLock { $0 = nil }
        PerfPlayStart.end("test over")
    }

    private func eventually(within seconds: Double = 10, _ arrived: () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while !arrived(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func picture() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 36), format: format).pngData { context in
            UIColor.brown.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        }
    }

    // MARK: - Play to first frame

    func test_play_opensItsInterval_andTheFirstFrameClosesIt_withTheRoute() async throws {
        let bundle = Bundle(for: RemediaPerfTraceTests.self)
        let clip = try XCTUnwrap(bundle.url(forResource: "muted-subtitles", withExtension: "mkv")
            ?? bundle.url(forResource: "muted-subtitles", withExtension: "mkv", subdirectory: "Fixtures"))
        let server = StubMediaProvider(id: "jellyfin:perf-\(UUID().uuidString)", kind: .jellyfin)
        MediaProviderRegistry.shared.register(server)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: server.id) }
        let movie = JellyfinFixtures.mediaItem("movie", providerID: server.id)
        let file = MediaSource(id: "a", container: "mkv", duration: 40, bitrate: nil, fileSize: nil, fileName: nil,
                               versionName: nil, videoResolution: "sd", videoTracks: [], audioTracks: [],
                               subtitleTracks: [], streamKind: .directPlay, streamURL: clip)
        server.detailResult = MediaItemDetail(item: movie, tagline: nil, genres: [], studios: [], cast: [], directors: [],
                                              writers: [], chapters: [], mediaSources: [file], trailerURL: nil,
                                              contentRating: nil, nextEpisode: nil, collections: [])
        server.streamResult = StreamInfo(source: file, playSessionID: "session", trackInfoAvailable: true)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let page = UIViewController()
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            (page.presentedViewController as? PlayerContainerViewController)?.viewModel?.stopPlayback()
            page.dismiss(animated: false)
            window.isHidden = true
            appWindow?.makeKey()
        }
        await eventually { page.view.window != nil }

        ProviderPlayer.play(movie, fromBeginning: true, from: page, onDismiss: nil)
        XCTAssertEqual(seen.of(.playToFirstFrame).first?.begins, true, "Play opened no interval")
        await eventually(within: 15) { self.seen.closed(.playToFirstFrame) }

        let ends = seen.of(.playToFirstFrame).filter { !$0.begins }
        XCTAssertEqual(ends.map(\.detail), ["Aether"], "the first frame closes the interval once, with the route and no title")
    }

    func test_aStartThatFails_closesItsInterval() async throws {
        let server = StubMediaProvider(id: "jellyfin:perf-\(UUID().uuidString)", kind: .jellyfin)
        MediaProviderRegistry.shared.register(server)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: server.id) }
        let movie = JellyfinFixtures.mediaItem("movie", providerID: server.id)   // the server answers nothing for it
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = UIViewController()
        window.rootViewController = page
        window.isHidden = false
        addTeardownBlock { @MainActor in page.dismiss(animated: false); window.isHidden = true }

        ProviderPlayer.play(movie, fromBeginning: true, from: page, onDismiss: nil)
        await eventually { self.seen.closed(.playToFirstFrame) }

        XCTAssertEqual(seen.of(.playToFirstFrame).map(\.begins), [true, false])
        XCTAssertEqual(seen.of(.playToFirstFrame).last?.detail, "failed")
    }

    // MARK: - The Guide

    func test_theGuidesApply_isOneInterval_madeThenKept() {
        let eight = Date(timeIntervalSince1970: 1_800_000_000)
        let lineup = (0..<3).map {
            UnifiedChannel(id: "perf:\($0)", sourceType: .genericM3U, sourceId: "perf", channelNumber: nil, name: "Channel \($0)")
        }
        let programmes = Dictionary(uniqueKeysWithValues: lineup.map { channel in
            (channel.id, [UnifiedProgram(id: "\(channel.id):0", channelId: channel.id, title: "A programme",
                                         startTime: eight, endTime: eight.addingTimeInterval(3600))])
        })
        let guide = EPGGuide(channels: lineup, programsByChannel: programmes, timelineStart: eight, totalMinutes: 120,
                             now: eight, categoryTitles: [], selectedCategory: nil, onCategorySelect: { _ in },
                             onFocus: { _, _ in }, onSelect: { _, _ in }, topInset: 0, remediaGuideWritten: 1)
        let (rows, layout) = (EPGGuide.Coordinator(guide), EPGLayout())

        _ = rows.apply(guide, to: layout)
        _ = rows.apply(guide, to: layout)

        let seen = seen.of(.guideApply)
        XCTAssertEqual(seen.map(\.begins), [true, false, true, false])
        XCTAssertEqual(seen.map(\.detail), ["3 channels", "made", "3 channels", "kept"])
    }

    // MARK: - Image decode

    func test_aPictureReadFromDisk_isDecodedInAnInterval() async throws {
        let url = try XCTUnwrap(URL(string: "http://192.168.1.100:8096/Items/\(UUID().uuidString)/Images/Primary"))
        let folder = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(ImageCacheManager.directoryName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(url.absoluteString.sha256Hash())
        try picture().write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }

        let image = await ImageCacheManager.shared.image(for: url, quality: .full)

        XCTAssertNotNil(image, "premise: the picture came from disk")
        XCTAssertTrue(seen.closed(.imageFileDecode))
        XCTAssertTrue(seen.of(.imageFileDecode).first?.detail.hasPrefix("disk ") == true)
    }

    func test_aDownloadedPicture_isDecodedInAnInterval() async throws {
        let pictures = try HeldPictures(picture: picture())
        pictures.release()
        let address = try await pictures.address()
        let url = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Backdrop"))

        let image = await ImageCacheManager.shared.image(for: url, quality: .full)

        XCTAssertNotNil(image, "premise: the picture was downloaded")
        XCTAssertTrue(seen.closed(.imageFileDecode))
        XCTAssertTrue(seen.of(.imageFileDecode).contains { $0.detail.hasPrefix("download ") })
    }

    // MARK: - A Continue Watching card

    func test_aContinueWatchingCard_isComposedInAnInterval_namedByItsLayer() async throws {
        let pictures = try HeldPictures(picture: picture())
        pictures.release()
        let address = try await pictures.address()
        let url = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Backdrop"))

        let card = await ContinueWatchingCardCompositor.image(
            .card, for: url, geometry: ContinueWatchingCardCompositor.Geometry(cardWidth: 410), scale: 1)

        XCTAssertNotNil(card, "premise: the card was made")
        XCTAssertTrue(seen.closed(.cardCompose))
        XCTAssertEqual(seen.of(.cardCompose).first?.detail, "card")
    }

    // MARK: - Top Shelf

    func test_aTopShelfRefresh_isOneInterval() async {
        await TopShelfFeed.refresh()
        XCTAssertEqual(seen.of(.topShelfRefresh).map(\.begins), [true, false])
    }
}
