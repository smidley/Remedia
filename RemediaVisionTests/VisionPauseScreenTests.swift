// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI
import XCTest
@testable import Remedia_Vision

/// The pause screen's times, as the Apple TV's: details after a while paused, then the art, then a
/// dimmer state; any input or playing drops it, and an open panel keeps it off.
@MainActor
final class VisionPauseScreenTests: XCTestCase {
    private func screen() -> VisionPauseScreen {
        let screen = VisionPauseScreen()
        screen.schedule = [(0.1, .info), (0.2, .art), (0.3, .dimmed)]
        return screen
    }

    private func wait(_ seconds: TimeInterval) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    func test_theAppleTVsTimes() {
        XCTAssertEqual(VisionPauseScreen().schedule.map(\.delay), [10, 30, 120])
        XCTAssertEqual(VisionPauseScreen().schedule.map(\.tier), [.info, .art, .dimmed])
    }

    func test_pausedLongEnough_theDetailsComeUp_thenTheArt_thenItDims() async {
        let screen = screen()
        screen.follow(paused: true)
        XCTAssertEqual(screen.tier, .frame)
        await wait(0.15)
        XCTAssertEqual(screen.tier, .info)
        await wait(0.1)
        XCTAssertEqual(screen.tier, .art)
        await wait(0.1)
        XCTAssertEqual(screen.tier, .dimmed)
    }

    func test_anyInput_dropsIt_andWhilePausedTheTimeStartsAgain() async {
        let screen = screen()
        screen.follow(paused: true)
        await wait(0.15)
        XCTAssertEqual(screen.tier, .info)
        screen.input()
        XCTAssertEqual(screen.tier, .frame)
        await wait(0.05)
        XCTAssertEqual(screen.tier, .frame, "the time starts again from the input")
        await wait(0.1)
        XCTAssertEqual(screen.tier, .info)
    }

    func test_playing_dropsIt_andNothingComesBack() async {
        let screen = screen()
        screen.follow(paused: true)
        await wait(0.15)
        screen.follow(paused: false)
        XCTAssertEqual(screen.tier, .frame)
        screen.input()
        await wait(0.2)
        XCTAssertEqual(screen.tier, .frame)
    }

    func test_anOpenPanel_keepsItOff_untilItCloses() async {
        let screen = screen()
        screen.follow(paused: true)
        screen.hold(true)
        await wait(0.15)
        XCTAssertEqual(screen.tier, .frame)
        screen.hold(false)
        await wait(0.15)
        XCTAssertEqual(screen.tier, .info)
    }

    func test_aTapOnThePicture_reachesThePauseScreen() async {
        let chrome = VisionChromeTimer()
        chrome.pause.schedule = [(0.1, .info)]
        chrome.pause.follow(paused: true)
        await wait(0.15)
        XCTAssertEqual(chrome.pause.tier, .info)
        chrome.poke(playing: false)
        XCTAssertEqual(chrome.pause.tier, .frame)
    }

    func test_itFadesAsTheAppleTVsDoes_andWithReduceMotionEveryChangeIsSimplyMade() {
        for tier in [VisionPauseScreen.Tier.frame, .info, .art, .dimmed] {
            XCTAssertNotNil(VisionPauseScreen.animation(to: tier, reduced: false))
            XCTAssertNil(VisionPauseScreen.animation(to: tier, reduced: true))
        }
        XCTAssertEqual(VisionPauseScreen.animation(to: .frame, reduced: false), .easeOut(duration: 0.5))
    }

    func test_whatItSays_isTheAppleTVsText() {
        let metadata = TitleMetadata(ratingKey: "1", type: "episode", title: "The Long Tide", summary: "A storm.",
                                     parentIndex: 2, grandparentTitle: "Harbour", index: 5)
        let content = VisionPauseContent(metadata: metadata, item: nil)
        XCTAssertEqual(content.title, "Harbour")
        XCTAssertEqual(content.detailLine, "Season 2, Episode 5 · The Long Tide")
        XCTAssertEqual(content.synopsis, "A storm.")
        XCTAssertNil(content.logo)
    }
}
