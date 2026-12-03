// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPlayerTickTests.swift
//  Remedia
//
//  The player's clock ticks ten times a second. Its time was a published property of the view model,
//  so every tick told the player's SwiftUI view to work out its whole body again. The time now has a
//  publisher of its own, which the controls and the progress reports follow, and a tick tells the view
//  model's observers nothing. The test plays the 40-second fixture in the app's own player, with no server.
//  Waits are by the clock.
//

import Combine
import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaPlayerTickTests: XCTestCase {

    private func eventually(in window: UIWindow, within seconds: TimeInterval = 3, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end {
            if !window.isKeyWindow { window.makeKey() }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private func labels(in root: UIView) -> [String] {
        root.subviews.flatMap { view -> [String] in
            let own = (view as? UILabel).flatMap { $0.isHidden ? nil : $0.text }.map { [$0] } ?? []
            return own + labels(in: view)
        }
    }

    func test_whileATitlePlays_theClocksTicksDoNotTellTheViewModelsObservers_andTheControlsStillFollowIt() async throws {
        let bundle = Bundle(for: Self.self)
        let clip = try XCTUnwrap(bundle.url(forResource: "muted-subtitles", withExtension: "mkv")
            ?? bundle.url(forResource: "muted-subtitles", withExtension: "mkv", subdirectory: "Fixtures"))
        let movie = JellyfinFixtures.mediaItem("movie")
        let file = MediaSource(id: "a", container: "mkv", duration: 40, bitrate: nil, fileSize: nil, fileName: nil,
                               versionName: nil, videoResolution: "sd", videoTracks: [], audioTracks: [],
                               subtitleTracks: [], streamKind: .directPlay, streamURL: clip)
        let detail = MediaItemDetail(item: movie, tagline: nil, genres: [], studios: [], cast: [], directors: [],
                                     writers: [], chapters: [], mediaSources: [file], trailerURL: nil,
                                     contentRating: nil, nextEpisode: nil, collections: [])
        let playback = ProviderPlayback(
            provider: StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin), item: movie, detail: detail,
            stream: StreamInfo(source: file, playSessionID: "session", trackInfoAvailable: true),
            extras: PlaybackExtras(markers: []))
        let player = UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        let page = try XCTUnwrap(PlayerPresenter.makeViewController(viewModel: player) as? PlayerContainerViewController)
        addTeardownBlock { @MainActor in
            player.stopPlayback()
            host.dismiss(animated: false)
            window.isHidden = true
            appWindow?.makeKey()
        }
        try await Task.sleep(for: .milliseconds(300))
        host.present(page, animated: false)
        await eventually(in: window, within: 90) { player.playbackState == .playing && player.currentTime > 1 }
        XCTAssertEqual(player.playbackState, .playing, "premise: the title plays")
        player.showControlsTemporarily()
        let bar = try XCTUnwrap(firstView(PlayerProgressBarView.self, in: page.view), "the player's progress bar")

        var told = 0
        let counting = player.objectWillChange.sink { told += 1 }
        let started = player.currentTime
        let shownBefore = labels(in: bar)
        try await Task.sleep(for: .seconds(2))
        counting.cancel()

        XCTAssertGreaterThan(player.currentTime, started + 1, "premise: the clock moved on")
        XCTAssertLessThan(told, 4, "each tick of the clock told the view model's observers, so the player's view was worked out again")
        XCTAssertNotEqual(labels(in: bar), shownBefore, "the progress bar no longer follows the clock")
    }

    private func firstView<T: UIView>(_ type: T.Type, in root: UIView) -> T? {
        if let view = root as? T { return view }
        for sub in root.subviews { if let found = firstView(type, in: sub) { return found } }
        return nil
    }
}
