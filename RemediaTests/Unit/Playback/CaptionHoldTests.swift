// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
import CoreGraphics
@testable import Remedia

/// A cue that was lifted clear of the controls keeps that baseline when the
/// controls go, until it ends; the next cue rests at the normal place.
///
/// The picture fills a 1000 x 1000 canvas: a resting cue's bottom edge is at 950,
/// and the controls lift it to `1000 - controlsFloor`.
@MainActor
final class CaptionHoldTests: XCTestCase {

    private let canvas = CGSize(width: 1_000, height: 1_000)
    private var model = SubtitleModel()
    private var overlay: CaptionOverlayView!

    private var lifted: CGFloat { canvas.height - SubtitleAdjustments.controlsFloor }

    override func setUp() {
        super.setUp()
        model = SubtitleModel()
        overlay = makeOverlay()
    }

    private func makeOverlay(videoSize: CGSize? = nil, heightUnits: Int = 0,
                             style: CaptionStyle = .default) -> CaptionOverlayView {
        let view = CaptionOverlayView(model: model, style: style, videoSize: videoSize ?? canvas,
                                      heightUnits: heightUnits)
        view.frame = CGRect(origin: .zero, size: canvas)
        return view
    }

    private func cue(_ id: Int, _ start: Double, _ end: Double, _ text: String = "Line one\nLine two",
                     placement: AetherSubtitleCue.TextPlacement? = nil) -> AetherSubtitleCue {
        AetherSubtitleCue(id: id, startTime: start, endTime: end, body: .text(text), placement: placement)
    }

    private func frames() -> [CGRect] {
        overlay.layoutIfNeeded()
        return overlay.subviews.filter { !($0 is ASSOverlayView) }.map(\.frame)
    }

    private func bottom() -> CGFloat { frames().first?.maxY ?? .nan }

    // MARK: The hold

    /// Controls appear and go halfway through a two-line cue: the text clears them,
    /// and stays there while the viewer finishes reading.
    func test_controlsGoingMidCue_leaveTheCueWhereTheControlsPutIt() {
        model.update(cues: [cue(1, 0, 10)])
        model.sourceTime = 1
        XCTAssertEqual(bottom(), 950, accuracy: 0.5)
        overlay.controlsVisible = true
        XCTAssertEqual(bottom(), lifted, accuracy: 0.5)
        overlay.controlsVisible = false
        XCTAssertEqual(bottom(), lifted, accuracy: 0.5, "the displayed cue holds its raised baseline")
    }

    /// The next cue returns to the normal place.
    func test_theNextCue_restsAtTheNormalPlace() {
        model.update(cues: [cue(1, 0, 5), cue(2, 5.1, 9, "Next")])
        model.sourceTime = 1
        overlay.controlsVisible = true
        overlay.controlsVisible = false
        model.sourceTime = 5.5
        XCTAssertEqual(bottom(), 950, accuracy: 0.5)
    }

    /// A cue that ends with nothing after it leaves no hold behind for a later cue.
    func test_aLaterCue_isNotHeldByAnEarlierOne() {
        model.update(cues: [cue(1, 0, 5), cue(2, 8, 12, "Later")])
        model.sourceTime = 1
        overlay.controlsVisible = true
        overlay.controlsVisible = false
        model.sourceTime = 6
        XCTAssertTrue(frames().isEmpty)
        model.sourceTime = 9
        XCTAssertEqual(bottom(), 950, accuracy: 0.5)
    }

    /// Controls toggled again and again during one cue: it never moves off the raised baseline.
    func test_togglingTheControlsRepeatedly_keepsTheCueRaised() {
        model.update(cues: [cue(1, 0, 10)])
        model.sourceTime = 1
        for _ in 0..<4 {
            overlay.controlsVisible = true
            XCTAssertEqual(bottom(), lifted, accuracy: 0.5)
            overlay.controlsVisible = false
            XCTAssertEqual(bottom(), lifted, accuracy: 0.5)
        }
    }

    /// A cue that appears while the controls are hidden is not held, and is lifted when they come.
    func test_aCueShownWhileTheControlsAreHidden_isNotHeld() {
        model.update(cues: [cue(1, 0, 10)])
        model.sourceTime = 1
        XCTAssertEqual(bottom(), 950, accuracy: 0.5)
        overlay.controlsVisible = true
        XCTAssertEqual(bottom(), lifted, accuracy: 0.5)
    }

    /// A seek during a held cue to another cue (or to none) lets go of the hold.
    func test_seekingDuringAHeldCue_letsGoOfTheHold() {
        model.update(cues: [cue(1, 0, 5), cue(2, 20, 30, "Elsewhere")])
        model.sourceTime = 1
        overlay.controlsVisible = true
        overlay.controlsVisible = false
        model.sourceTime = 25
        XCTAssertEqual(bottom(), 950, accuracy: 0.5)
        // And back to the first cue: it is a new showing, not the held one.
        model.sourceTime = 2
        XCTAssertEqual(bottom(), 950, accuracy: 0.5)
    }

    /// A seek that stays inside the same cue changes nothing on screen.
    func test_seekingInsideTheHeldCue_keepsItRaised() {
        model.update(cues: [cue(1, 0, 10)])
        model.sourceTime = 1
        overlay.controlsVisible = true
        overlay.controlsVisible = false
        model.sourceTime = 7
        XCTAssertEqual(bottom(), lifted, accuracy: 0.5)
    }

    /// A cue that starts while a held one is still up shares its raised band, so the two never
    /// collide; it rests at the normal place once the held one has ended.
    func test_aCueOverlappingAHeldOne_stacksClearOfIt_thenRestsNormally() {
        model.update(cues: [cue(1, 0, 5, "First"), cue(2, 3, 9, "Second")])
        model.sourceTime = 1
        overlay.controlsVisible = true
        overlay.controlsVisible = false
        model.sourceTime = 4
        let both = frames()
        XCTAssertEqual(both.count, 2)
        XCTAssertFalse(both[0].intersects(both[1]))
        XCTAssertLessThanOrEqual(both.map(\.maxY).max() ?? .nan, lifted + 0.5)
        model.sourceTime = 6
        XCTAssertEqual(bottom(), 950, accuracy: 0.5)
    }

    /// A long sign the controls never lifted does not pin later dialogue at the raised baseline.
    func test_aLongSign_doesNotPinTheDialogueAfterIt() {
        let sign = AetherSubtitleCue.TextPlacement(alignment: 8, position: CGPoint(x: 0.5, y: 0.1))
        model.update(cues: [cue(1, 0, 60, "Sign", placement: sign), cue(2, 10, 12, "Hi"), cue(3, 14, 16, "Later")])
        model.sourceTime = 11
        overlay.controlsVisible = true
        overlay.controlsVisible = false
        model.sourceTime = 15
        let later = frames().filter { $0.maxY > 500 }
        XCTAssertEqual(later.count, 1)
        XCTAssertEqual(later.first?.maxY ?? .nan, 950, accuracy: 0.5)
    }

    /// Subtitles turned on mid-cue, after the controls went while the overlay was hidden, hold nothing.
    func test_aHiddenOverlay_holdsNothing() {
        model.update(cues: [cue(1, 0, 10)])
        model.sourceTime = 1
        overlay.controlsVisible = true
        overlay.isHidden = true
        overlay.controlsVisible = false
        overlay.isHidden = false
        XCTAssertEqual(bottom(), 950, accuracy: 0.5)
    }

    /// A cue that did not need lifting (the Height setting already clears the controls) does not move.
    func test_aCueAlreadyClearOfTheControls_doesNotMove() {
        overlay = makeOverlay(heightUnits: 25)
        model.update(cues: [cue(1, 0, 10)])
        model.sourceTime = 1
        let resting = bottom()
        XCTAssertEqual(resting, 450, accuracy: 0.5)
        overlay.controlsVisible = true
        XCTAssertEqual(bottom(), resting, accuracy: 0.5)
        overlay.controlsVisible = false
        XCTAssertEqual(bottom(), resting, accuracy: 0.5)
    }

    /// A cue the author put above the controls stays where it asked to be.
    func test_anAuthoredCueClearOfTheControls_staysPut() {
        let high = AetherSubtitleCue.TextPlacement(alignment: 1, position: CGPoint(x: 0.1, y: 0.4))
        model.update(cues: [cue(1, 0, 10, placement: high)])
        model.sourceTime = 1
        let resting = frames().first?.minY ?? .nan
        overlay.controlsVisible = true
        overlay.controlsVisible = false
        XCTAssertEqual(frames().first?.minY ?? .nan, resting, accuracy: 0.5)
    }

    /// A cue the author put low is lifted by the controls and then held, like the default band's.
    func test_aLowAuthoredCue_isLiftedThenHeld() {
        let low = AetherSubtitleCue.TextPlacement(alignment: 1, position: CGPoint(x: 0.1, y: 0.99))
        model.update(cues: [cue(1, 0, 10, placement: low)])
        model.sourceTime = 1
        overlay.controlsVisible = true
        XCTAssertEqual(bottom(), lifted, accuracy: 0.5)
        overlay.controlsVisible = false
        XCTAssertEqual(bottom(), lifted, accuracy: 0.5)
        model.update(cues: [cue(1, 0, 10, placement: low), cue(2, 11, 20, placement: low)])
        model.sourceTime = 12
        XCTAssertEqual(bottom(), 950, accuracy: 0.5)
    }

    /// Letterboxed picture and large type: the held baseline is the one the controls set.
    func test_letterboxedPicture_holdsTheControlsBaseline() {
        overlay = makeOverlay(videoSize: CGSize(width: 2_000, height: 800))
        model.update(cues: [cue(1, 0, 10)])
        model.sourceTime = 1
        overlay.controlsVisible = true
        let raised = bottom()
        XCTAssertEqual(raised, lifted, accuracy: 0.5)
        overlay.controlsVisible = false
        XCTAssertEqual(bottom(), raised, accuracy: 0.5)
    }

    func test_largeType_holdsTheControlsBaseline() {
        var style = CaptionStyle.default
        style.fontScale = 2
        style.isSystemDefault = false
        overlay = makeOverlay(style: style)
        model.update(cues: [cue(1, 0, 10, "A long line that has to wrap across more than one line of large type")])
        model.sourceTime = 1
        overlay.controlsVisible = true
        let raised = bottom()
        XCTAssertEqual(raised, lifted, accuracy: 0.5)
        overlay.controlsVisible = false
        XCTAssertEqual(bottom(), raised, accuracy: 0.5)
    }

    /// A change of style while a cue is held rebuilds the cue but keeps the hold.
    func test_aStyleChange_keepsTheHold() {
        model.update(cues: [cue(1, 0, 10)])
        model.sourceTime = 1
        overlay.controlsVisible = true
        overlay.controlsVisible = false
        var style = CaptionStyle.default
        style.isSystemDefault = false
        style.fontScale = 1.2
        overlay.style = style
        XCTAssertEqual(bottom(), lifted, accuracy: 0.5)
    }

    // MARK: libass

    private func linePosition() -> Double {
        overlay.layoutIfNeeded()
        return overlay.subviews.compactMap { $0 as? ASSOverlayView }.first?.linePosition ?? .nan
    }

    /// libass lifts dialogue by one line position for the whole track: it holds while a
    /// cue that was displayed as the controls went is still displayed.
    func test_libassLinePosition_holdsWithTheCue() {
        let header = "[Script Info]\nPlayResX: 384\nPlayResY: 288\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize\nStyle: Default,Arial,20\n"
        let track = ASSTrackSource(trackId: 1, header: header, fonts: [])
        overlay.assTrack = track
        func ass(_ id: Int, _ s: Double, _ e: Double) -> AetherSubtitleCue {
            AetherSubtitleCue(id: id, startTime: s, endTime: e,
                              body: .assEvents("\(id),0,Default,,0,0,0,,Hello"))
        }
        model.update(cues: [ass(1, 0, 5), ass(2, 6, 9)])
        model.sourceTime = 1
        overlay.layoutIfNeeded()
        let resting = linePosition()
        XCTAssertEqual(resting, 0, accuracy: 0.01)
        overlay.controlsVisible = true
        overlay.layoutIfNeeded()
        let raised = linePosition()
        XCTAssertGreaterThan(raised, 0)
        overlay.controlsVisible = false
        overlay.layoutIfNeeded()
        XCTAssertEqual(linePosition(), raised, accuracy: 0.01)
        model.sourceTime = 7
        overlay.layoutIfNeeded()
        XCTAssertEqual(linePosition(), 0, accuracy: 0.01)
    }

    /// A positioned libass event (a sign) is not lifted by the line position, so it holds nothing.
    func test_aPositionedLibassEvent_doesNotPinTheLinePosition() {
        let header = "[Script Info]\nPlayResX: 384\nPlayResY: 288\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize\nStyle: Default,Arial,20\n"
        overlay.assTrack = ASSTrackSource(trackId: 1, header: header, fonts: [])
        let sign = AetherSubtitleCue(id: 1, startTime: 0, endTime: 60,
                                     body: .assEvents("1,0,Default,,0,0,0,,{\\pos(192,40)}Sign"))
        let line = AetherSubtitleCue(id: 2, startTime: 20, endTime: 22,
                                     body: .assEvents("2,0,Default,,0,0,0,,Dialogue"))
        let next = AetherSubtitleCue(id: 3, startTime: 30, endTime: 32,
                                     body: .assEvents("3,0,Default,,0,0,0,,Later"))
        model.update(cues: [sign, line, next])
        model.sourceTime = 21
        overlay.controlsVisible = true
        XCTAssertGreaterThan(linePosition(), 0)
        overlay.controlsVisible = false
        XCTAssertGreaterThan(linePosition(), 0)
        model.sourceTime = 31
        XCTAssertEqual(linePosition(), 0, accuracy: 0.01, "the sign, still up, holds nothing")
    }
}
