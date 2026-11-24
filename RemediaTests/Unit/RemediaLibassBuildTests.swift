// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLibassBuildTests.swift
//  RemediaTests
//
//  An ASS/SSA track built its libass renderer on
//  the main thread, a library, a renderer, a font list and the file's fonts, before its setter
//  returned, and a track chosen while its title loaded was handed over twice, once with no fonts.
//
//  The fixture `ass-subtitles.mkv` is ten seconds, 64x36, silent, with one English ASS track of two
//  lines and an attachment named like a font that is none (so no font's licence comes with the
//  repository). It was made with ffmpeg 8.1:
//    ffmpeg -f lavfi -i color=c=black:s=64x36:r=5:d=10 -f lavfi -i anullsrc=r=8000:cl=mono -i subs.ass
//      -map 0:v -map 1:a -map 2:s -t 10 -c:v libx264 -preset veryslow -crf 40 -pix_fmt yuv420p
//      -c:a aac -b:a 8k -c:s ass -metadata:s:s:0 language=eng
//      -attach RemediaTest.ttf -metadata:s:t mimetype=application/x-truetype-font
//      -map_metadata -1 -fflags +bitexact -flags:v +bitexact -flags:a +bitexact ass-subtitles.mkv
//

import Combine
import XCTest
import os
@testable import Remedia

@MainActor
final class RemediaLibassBuildTests: XCTestCase {

    private static let header = """
    [Script Info]
    PlayResX: 1920
    PlayResY: 1080

    [V4+ Styles]
    Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
    Style: Default,Helvetica Neue,60,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,10,10,40,1

    [Events]
    Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text

    """

    /// The header with a line of its own, so a test knows its builds from those other tests left
    /// running.
    private static func taggedHeader(_ tag: String) -> String {
        header.replacingOccurrences(of: "[Script Info]\n", with: "[Script Info]\nTitle: \(tag) \(UUID())\n")
    }

    /// Hears, on the thread that built it, the header of each libass built until the test ends.
    private func watchBuilds(_ heard: @escaping @Sendable (String) -> Void) {
        LibassRenderer.whenBuilt.withLock { $0 = heard }
        addTeardownBlock { LibassRenderer.whenBuilt.withLock { $0 = nil } }
    }

    private func modelWithALine() -> SubtitleModel {
        let model = SubtitleModel()
        model.update(cues: [AetherSubtitleCue(id: 1, startTime: 0, endTime: 10,
                                              body: .assEvents("0,0,Default,,0,0,0,,Hello"))])
        return model
    }

    /// Waits by the clock, six seconds at most, for `done`.
    private func until(_ what: String, _ done: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !done(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(done(), what)
    }

    /// Handing the overlay an ASS track built libass there and then, on the main thread, before the
    /// setter returned. It is built off the main thread now, and what the overlay holds reaches it
    /// once it is up.
    func test_anASSTrackHandedToTheOverlay_isNotBuiltInTheSetter_andItsLinesReachLibassOnceItIs() async throws {
        let view = ASSOverlayView(model: modelWithALine())

        view.track = ASSTrackSource(trackId: 3, header: Self.header, fonts: [])

        XCTAssertEqual(view.renderedEventCount, 0, "libass was built in the setter, on the main thread")
        XCTAssertTrue(view.isRendering, "a track being built is libass's, so its lines do not flash up as plain captions meanwhile")
        try await until("the track's line reached libass once it was built") { view.renderedEventCount == 1 }
        XCTAssertTrue(view.isRendering)
    }

    /// A track taken away while libass is being built for it is never taken up: the build that ends
    /// after it is dropped.
    func test_anASSTrackTakenAwayWhileItIsBuilt_isNeverTakenUp() async throws {
        let header = Self.taggedHeader("taken away")
        let ended = OSAllocatedUnfairLock(initialState: false)
        watchBuilds { built in if built == header { ended.withLock { $0 = true } } }
        let view = ASSOverlayView(model: modelWithALine())

        view.track = ASSTrackSource(trackId: 3, header: header, fonts: [])
        view.track = nil

        XCTAssertFalse(view.isRendering, "no track, so nothing of libass's")
        try await until("the build for the track taken away ended") { ended.withLock { $0 } }
        try await Task.sleep(for: .milliseconds(200))   // its end reaches the main actor
        XCTAssertFalse(view.isRendering, "the build for the track taken away was taken up")
        XCTAssertEqual(view.renderedEventCount, 0, "the build for the track taken away was fed its lines")
    }

    /// A track replaced while libass is being built for it is never taken up either, also when its
    /// build ends before the new track's. Taken up, it would draw the track before's lines in that
    /// track's styles until the new one was built.
    func test_anASSTrackReplacedWhileItIsBuilt_isNeverTakenUp_andTheNewOneIs() async throws {
        let first = Self.taggedHeader("replaced")
        let second = Self.taggedHeader("replacing")
        let ended = OSAllocatedUnfairLock<Set<String>>(initialState: [])
        let release = DispatchSemaphore(value: 0)
        watchBuilds { header in
            ended.withLock { _ = $0.insert(header) }
            // The new track's build waits here until the replaced one's end has been seen.
            if header == second { _ = release.wait(timeout: .now() + 6) }
        }
        addTeardownBlock { release.signal() }
        let view = ASSOverlayView(model: modelWithALine())

        view.track = ASSTrackSource(trackId: 3, header: first, fonts: [])
        view.track = ASSTrackSource(trackId: 4, header: second, fonts: [])

        try await until("the replaced track's build ended") { ended.withLock { $0.contains(first) } }
        try await Task.sleep(for: .milliseconds(200))   // its end reaches the main actor
        XCTAssertEqual(view.renderedEventCount, 0, "the replaced track's libass was taken up for the new track")
        XCTAssertTrue(view.isRendering, "the new track's libass is still being built")
        release.signal()
        try await until("the new track's libass was taken up, with the line") { view.renderedEventCount == 1 }
    }

    /// A line that arrives while libass is built for a new track reaches that track's libass once it
    /// is up, with the lines there before. Fed to the track before meanwhile, a line would count as
    /// fed and never reach the new one; fed from what the model held when the build began, the new
    /// line would be missing.
    func test_aLineThatArrivesWhileANewTrackIsBuilt_reachesThatTracksLibass() async throws {
        let model = modelWithALine()
        let view = ASSOverlayView(model: model)
        view.track = ASSTrackSource(trackId: 3, header: Self.header, fonts: [])
        try await until("the first track's line reached libass") { view.renderedEventCount == 1 }

        view.track = ASSTrackSource(trackId: 4, header: Self.header, fonts: [])
        model.update(cues: model.cues + [AetherSubtitleCue(id: 2, startTime: 0, endTime: 10,
                                                           body: .assEvents("0,0,Default,,0,0,0,,Arrived meanwhile"))])

        try await until("the line there and the one that arrived while the new track was built reached its libass") {
            view.renderedEventCount == 2
        }
    }

    /// libass is built off the main thread. The overlay asks for it from the main actor, where a
    /// `nonisolated async` function runs unless it hands its work elsewhere (the target's
    /// NonisolatedNonsending), so the build is watched on the thread that does it.
    func test_libassIsBuilt_offTheMainThread() async throws {
        let header = Self.taggedHeader("thread")
        let onMain = OSAllocatedUnfairLock<Bool?>(initialState: nil)
        watchBuilds { built in
            guard built == header else { return }
            let main = Thread.isMainThread
            onMain.withLock { $0 = main }
        }
        let view = ASSOverlayView(model: modelWithALine())

        view.track = ASSTrackSource(trackId: 3, header: header, fonts: [])

        try await until("libass was built for the track") { onMain.withLock { $0 } != nil }
        XCTAssertEqual(onMain.withLock { $0 }, false, "libass was built on the main thread")
    }

    /// A saved subtitle choice picks its track as soon as the file's tracks are known, while the
    /// engine is still starting the title. The player handed that track over with no fonts, and again
    /// with them once the load had returned: libass was built twice, the first time for nothing. It is
    /// handed over once, with the fonts the file carries. A real load of the fixture in the engine.
    func test_anASSTrackChosenWhileItsTitleLoads_isHandedOverOnce_withTheFontsTheFileCarries() async throws {
        let bundle = Bundle(for: Self.self)
        let clip = try XCTUnwrap(bundle.url(forResource: "ass-subtitles", withExtension: "mkv")
            ?? bundle.url(forResource: "ass-subtitles", withExtension: "mkv", subdirectory: "Fixtures"))
        let player = AetherPlayer()
        addTeardownBlock { @MainActor in player.stop() }
        var loaded = false
        var chosenWhileLoading: Bool?
        var handed: [ASSTrackSource] = []
        var watching = Set<AnyCancellable>()
        // As the player's view model chooses a saved subtitle: on the first list of the file's tracks.
        player.$subtitleTracks
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { tracks in
                guard chosenWhileLoading == nil, let ass = tracks.first(where: { $0.codec?.lowercased() == "ass" }) else { return }
                chosenWhileLoading = !loaded
                player.selectSubtitleTrack(id: ass.id)
            }
            .store(in: &watching)
        player.$assTrack
            .compactMap { $0 }
            .sink { handed.append($0) }
            .store(in: &watching)

        try await player.load(url: clip, headers: nil, startTime: nil)
        loaded = true
        try await Task.sleep(for: .milliseconds(500))   // what the load set off lands a turn or two later

        XCTAssertEqual(chosenWhileLoading, true, "premise: the ASS track was chosen while its title was still loading")
        XCTAssertEqual(handed.map { $0.fonts.map(\.name) }, [["RemediaTest.ttf"]],
                       "the track is handed to libass once, with the font the file carries")
    }
}
