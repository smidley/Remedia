// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import MediaAccessibility
import QuartzCore
import UIKit
import XCTest
@testable import Remedia

/// The light on a case of the Time Machine's shelf that goes by how far the case is open: the shadow a
/// disc case's lid casts on its tray, and the reflection in a tape's reel window.
/// Each goes by the one progress its case goes by already (how far the lid is open, how far the tape is
/// out of its sleeve), and gets to its place on the case's own clock, so a focus move that turns back
/// midway turns the light back with the case.
@MainActor
final class RemediaTimeCaseLightTests: XCTestCase {
    // MARK: The lid's shadow: the rule

    func test_theLidsShadow_isNotDrawnUnderAShutLid_andNarrowsToTheHingeAndGathersAsTheLidOpens() {
        let shut = RemediaTimeLidShadow.cast(opening: 0), opened = RemediaTimeLidShadow.cast(opening: 1)
        // A Blu-ray's lid is clear plastic: a shadow drawn under a shut lid shows through it, and a case at
        // rest on the shelf would no longer look as it did.
        XCTAssertEqual(shut.strength, 0, "a shadow is drawn under a shut lid")
        XCTAssertEqual(shut.reach, 1, "as the lid lifts, its shadow does not set out from across the whole tray")
        XCTAssertGreaterThan(opened.reach, 0.2, "an open lid casts no shadow to speak of on the hinge side")
        XCTAssertLessThan(opened.reach, 0.5, "with the lid open, the shadow reaches the middle of the disc, where its art is read")
        XCTAssertGreaterThan(opened.strength, 0.3, "an open lid's shadow is too faint to suggest any depth")
        var last = shut
        for step in 1...10 {
            let now = RemediaTimeLidShadow.cast(opening: CGFloat(step) / 10)
            XCTAssertLessThan(now.reach, last.reach, "the shadow does not narrow as the lid opens, at step \(step) of 10")
            XCTAssertGreaterThan(now.strength, last.strength, "the shadow does not gather as the lid opens, at step \(step) of 10")
            last = now
        }
        // A straight line, as the lid's own turn is: on one clock the two are in step at every moment.
        let half = RemediaTimeLidShadow.cast(opening: 0.5)
        XCTAssertEqual(half.reach, (shut.reach + opened.reach) / 2, accuracy: 0.0001, "halfway open, the shadow does not reach halfway between")
        XCTAssertEqual(half.strength, (shut.strength + opened.strength) / 2, accuracy: 0.0001, "halfway open, the shadow is not halfway as strong")
        // Whatever it is asked, it is a shadow on the tray.
        for opening: CGFloat in [-3, -0.1, 1.2, 40] {
            let cast = RemediaTimeLidShadow.cast(opening: opening)
            XCTAssertEqual(cast.reach, opening < 0 ? shut.reach : opened.reach, "a lid said to be \(opening) of the way open")
            XCTAssertEqual(cast.strength, opening < 0 ? shut.strength : opened.strength, "a lid said to be \(opening) of the way open")
        }
    }

    // MARK: The lid's shadow: on the tray

    func test_onADiscCase_theShadowIsDrawnOnTheTrayItself_fromTheHinge_overTheDisc_andNowherePastTheTray() async throws {
        let shut = RemediaTimeLidShadow.cast(opening: 0), opened = RemediaTimeLidShadow.cast(opening: 1)
        // A DVD's case and a Blu-ray's, each as it stands at rest and as it is held, its lid open; and a tape.
        let dvd = try (rest: parts(of: restingCase(of: 2001)), held: parts(of: heldCase(of: 2001)))
        let bluRay = try (rest: parts(of: restingCase(of: 2012)), held: parts(of: heldCase(of: 2012)))
        let tape = try parts(of: heldCase(of: 1990))
        // That nothing is on its way is said of each half a second after it was laid out.
        try await Task.sleep(for: .milliseconds(500))
        for (year, rest, held) in [(2001, dvd.rest, dvd.held), (2012, bluRay.rest, bluRay.held)] {
            XCTAssertFalse(held.tray.isHidden, "premise: a film of \(year) is kept in a disc case, which has a tray")
            XCTAssertEqual(held.lid.layer.anchorPoint.x, 0, "premise: the lid is hinged at the tray's left edge")
            XCTAssertGreaterThan(turn(held.lid.layer.transform), 1, "premise: held, a disc case's lid stands open")
            XCTAssertEqual(turn(rest.lid.layer.transform), 0, "premise: at rest, a disc case's lid is shut")
            for (parts, cast, how) in [(rest, shut, "at rest"), (held, opened, "held")] {
                let tray = parts.tray, shade = tray.lidShadow.layer
                XCTAssertTrue(shade.superlayer === tray.layer, "\(year), \(how): the shadow is not drawn on the tray itself")
                XCTAssertTrue(tray.layer.sublayers?.last === shade, "\(year), \(how): something on the tray lies over the lid's shadow, which falls across the disc too")
                XCTAssertTrue(tray.bounds.contains(shade.frame), "\(year), \(how): the shadow lies past the tray, at \(shade.frame) in \(tray.bounds)")
                XCTAssertGreaterThan(shade.frame.height, tray.bounds.height * 0.9, "\(year), \(how): the shadow does not run down the hinge")
                XCTAssertTrue(shade.masksToBounds, "\(year), \(how): the shadow can be drawn past the tray")
                // The tray draws its own outline with corners of 8 (`RemediaTimeDiscTray.draw`). Cut any squarer,
                // the shadow's darkest part, at the hinge, shows past the tray's two rounded corners there.
                XCTAssertEqual(shade.cornerRadius, 8, "\(year), \(how): the shadow is not cut to the tray's own rounded corners")
                XCTAssertEqual(shade.frame.minX, 0, accuracy: 2, "\(year), \(how): the shadow does not start at the hinge")
                XCTAssertEqual(shade.startPoint.x, 0, "\(year), \(how): the shadow does not start at the hinge")
                let dark = (shade.colors ?? []).map { ($0 as! CGColor).alpha }
                XCTAssertGreaterThan(dark.first ?? 0, 0.3, "\(year), \(how): the shadow is too faint at the hinge to be seen")
                XCTAssertEqual(dark.last, 0, "\(year), \(how): the shadow does not fade out at the end of its reach")
                XCTAssertEqual(dark, dark.sorted(by: >), "\(year), \(how): the shadow is not darkest at the hinge")
                XCTAssertEqual(shade.endPoint.x, cast.reach, accuracy: 0.0001, "\(year), \(how): the shadow does not reach as far as the lid's pose says")
                XCTAssertEqual(shade.opacity, cast.strength, accuracy: 0.0001, "\(year), \(how): the shadow is not as strong as the lid's pose says")
                XCTAssertTrue((shade.animationKeys() ?? []).isEmpty, "\(year), \(how): a case that was simply laid out has its shadow on its way somewhere")
            }
            // Held, the lid is open and the disc is read: the shadow suggests depth and leaves the art readable.
            let shade = held.tray.lidShadow.layer
            let darkest = ((shade.colors ?? []).first.map { ($0 as! CGColor).alpha } ?? 1) * CGFloat(shade.opacity)
            XCTAssertLessThanOrEqual(darkest, 0.45, "\(year): under an open lid the shadow is darker than leaves the disc's art readable")
            XCTAssertGreaterThanOrEqual(darkest, 0.25, "\(year): under an open lid the shadow is too faint to suggest any depth")
            // At rest the lid is shut, and a Blu-ray's is clear plastic: nothing of the shadow is drawn.
            XCTAssertEqual(rest.tray.lidShadow.layer.opacity, 0, "\(year): a case at rest draws the lid's shadow, which shows through a clear lid")
        }
        // A tape has no tray to cast a shadow on, and a held tape's lid stays shut.
        XCTAssertTrue(tape.tray.isHidden, "premise: a tape's sleeve has no tray")
        XCTAssertEqual(tape.tray.lidShadow.layer.endPoint.x, shut.reach, "a tape's sleeve is said to stand open")
        XCTAssertEqual(tape.tray.lidShadow.layer.opacity, 0, "a tape's sleeve is said to stand open")
    }

    func test_asADiscCaseComesIntoFocus_theShadowGoesWithTheLid_onTheLidsOwnClock_fromAShutLidsToAnOpenOnes() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "with Reduce Motion nothing is on its way")
        slowCases()
        let machine = try await machine(films: 2000...2004)
        defer { machine.close() }
        let parts = try parts(of: shownCase(0, in: machine))
        let shade = parts.tray.lidShadow.layer
        let shut = RemediaTimeLidShadow.cast(opening: 0), opened = RemediaTimeLidShadow.cast(opening: 1)
        XCTAssertEqual(shade.endPoint.x, shut.reach, "at rest, the shadow is not set to come from across the whole tray")
        XCTAssertEqual(shade.opacity, 0, "at rest, under its shut lid, the shadow is drawn")

        try await focus(parts.cell, in: machine.page)
        let lid = try XCTUnwrap(move(of: parts.lid.layer, "transform"), "premise: a disc case's lid opens as the case comes into focus")
        let reach = try XCTUnwrap(move(of: shade, "endPoint"), "the shadow's reach does not go with the lid: it is simply there")
        let strength = try XCTUnwrap(move(of: shade, "opacity"), "the shadow's strength does not go with the lid: it is simply there")
        assertOneClock(reach, lid, "the shadow's reach is on another clock than the lid")
        assertOneClock(strength, lid, "the shadow's strength is on another clock than the lid")
        XCTAssertEqual(point(reach.fromValue)?.x, shut.reach, "the shadow does not set out from a shut lid's")
        XCTAssertEqual(number(strength.fromValue), shut.strength, "the shadow does not set out from a shut lid's")
        XCTAssertEqual(shade.endPoint.x, opened.reach, accuracy: 0.0001, "the shadow is not on its way to an open lid's")
        XCTAssertEqual(shade.opacity, opened.strength, accuracy: 0.0001, "the shadow is not on its way to an open lid's")

        // What is carried to the film's page is a true copy of the case as it is held: its shadow too.
        let carried = try self.parts(of: parts.cell.carried(held: true)), copy = carried.tray.lidShadow.layer
        XCTAssertEqual(copy.endPoint, shade.endPoint, "the copy of a held case has another shadow than the case")
        XCTAssertEqual(copy.opacity, shade.opacity, "the copy of a held case has another shadow than the case")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue((copy.animationKeys() ?? []).isEmpty, "the copy is drawn as the case is held: nothing on it is on its way")
        XCTAssertNotNil(move(of: shade, "endPoint"), "premise: half a second on, the case's own shadow is still on its way")

        // A case that is handed on to another film leaves nothing on its way.
        parts.cell.prepareForReuse()
        XCTAssertTrue((shade.animationKeys() ?? []).isEmpty, "a case handed on to another film still has its shadow on its way")
    }

    func test_aFocusMoveThatTurnsBackMidway_turnsTheShadowBackWithTheLid_fromWhereTheLidStands() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "with Reduce Motion nothing is on its way")
        slowCases()
        let machine = try await machine(films: 2000...2004)
        defer { machine.close() }
        let parts = try parts(of: shownCase(0, in: machine))
        let shade = parts.tray.lidShadow.layer
        try await focus(parts.cell, in: machine.page)
        let full = turn(parts.lid.layer.transform)
        XCTAssertGreaterThan(full, 1, "premise: a disc case's lid swings well open")
        try await wait("the lid is part of the way open") {
            let now = self.turn(parts.lid.layer.presentation()?.transform ?? parts.lid.layer.transform) / full
            return now > 0.1 && now < 0.9
        }

        // Focus leaves the case while its lid is still opening.
        try await focus(machine.dial, in: machine.page)
        let back = try XCTUnwrap(move(of: parts.lid.layer, "transform"), "premise: the lid turns back as focus leaves the case")
        let from = try XCTUnwrap((back.fromValue as? NSValue)?.caTransform3DValue, "premise: the lid turns back from where it stands")
        let stood = turn(from) / full
        XCTAssertTrue(stood > 0.05 && stood < 0.95, "premise: the lid turned back part of the way open, and stood \(stood) of the way")
        let cast = RemediaTimeLidShadow.cast(opening: stood), shut = RemediaTimeLidShadow.cast(opening: 0)
        let reach = try XCTUnwrap(move(of: shade, "endPoint"), "the shadow's reach does not turn back with the lid")
        let strength = try XCTUnwrap(move(of: shade, "opacity"), "the shadow's strength does not turn back with the lid")
        XCTAssertEqual(Double(point(reach.fromValue)?.x ?? -1), Double(cast.reach), accuracy: 0.02,
                       "the shadow turns back from another place than where the lid stands, \(stood) of the way open")
        XCTAssertEqual(number(strength.fromValue) ?? -1, cast.strength, accuracy: 0.02,
                       "the shadow turns back from another strength than the lid's pose has, \(stood) of the way open")
        assertOneClock(reach, back, "the shadow's reach turns back on another clock than the lid")
        assertOneClock(strength, back, "the shadow's strength turns back on another clock than the lid")
        XCTAssertEqual(shade.endPoint.x, shut.reach, "the shadow is not on its way back to a shut lid's")
        XCTAssertEqual(shade.opacity, shut.strength, "the shadow is not on its way back to a shut lid's")
    }

    /// A test cannot switch tvOS's Reduce Motion on. The light goes by the app's own word for it, which
    /// is tvOS's unless a test says otherwise; the lid itself asks tvOS, so here it still turns.
    func test_withReduceMotionOn_anOpenLidsShadowIsSimplyThere_andNoLightPassesAcrossATapesWindow() async throws {
        let real = RemediaMotion.isReduced
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = real }
        // Left to the app, the light passes across a tape's window unless Reduce Motion or Dim Flashing
        // Lights is on. The tests of the sweep itself say that it does, and never ask the app.
        RemediaMotion.isReduced = { false }
        XCTAssertEqual(RemediaTimeReelLight.sweeps(), !MADimFlashingLightsEnabled(),
                       "with Reduce Motion off, the light does not pass across a tape's window exactly when Dim Flashing Lights is off")
        RemediaMotion.isReduced = { true }
        XCTAssertFalse(RemediaTimeReelLight.sweeps(), "with Reduce Motion on, the light still passes across a tape's window")
        slowCases()
        let machine = try await machine(films: 2000...2004)
        defer { machine.close() }
        let parts = try parts(of: shownCase(0, in: machine))
        let shade = parts.tray.lidShadow.layer, opened = RemediaTimeLidShadow.cast(opening: 1)
        try await focus(parts.cell, in: machine.page)
        // Half a second on, a move of three seconds would still be under way: the lid's own is.
        try await Task.sleep(for: .milliseconds(500))
        if !UIAccessibility.isReduceMotionEnabled {
            XCTAssertNotNil(move(of: parts.lid.layer, "transform"), "premise: the lid asks tvOS, so here it is still turning")
        }
        XCTAssertTrue((shade.animationKeys() ?? []).isEmpty, "with Reduce Motion on, the shadow is on its way somewhere")
        XCTAssertEqual(shade.endPoint.x, opened.reach, accuracy: 0.0001, "with Reduce Motion on, the shadow is not the one of the settled pose")
        XCTAssertEqual(shade.opacity, opened.strength, accuracy: 0.0001, "with Reduce Motion on, the shadow is not the one of the settled pose")
    }

    // MARK: The light in a tape's window: the rule

    func test_theLightInATapesWindow_isPastTheWindowsFootWithTheTapeIn_andMovesUpTheWindowAsTheTapeComesOut() {
        let tape = CGRect(x: 0, y: 0, width: 125, height: 228)
        let window = RemediaTimeReelLight.window(in: tape), box = window.boundingBoxOfPath
        XCTAssertFalse(window.isEmpty, "the tape has no window")
        XCTAssertTrue(tape.contains(box), "the window is not on the tape, at \(box)")
        XCTAssertGreaterThan(box.minY, tape.height * 0.7, "the window is not the lower one, which is the one that comes out from under the sleeve")
        XCTAssertGreaterThan(box.width, tape.width * 0.3, "the window is narrower than the picture's")
        XCTAssertGreaterThan(box.height, tape.height * 0.15, "the window is shorter than the picture's")
        // Twice the size, the same window twice the size: it is a part of the tape's picture.
        let twice = RemediaTimeReelLight.window(in: CGRect(x: 0, y: 0, width: 250, height: 456)).boundingBoxOfPath
        XCTAssertEqual(twice.minY, box.minY * 2, accuracy: 0.001)
        XCTAssertEqual(twice.width, box.width * 2, accuracy: 0.001)

        let tapeIn = RemediaTimeReelLight.place(slide: 0), out = RemediaTimeReelLight.place(slide: 1)
        XCTAssertGreaterThan(tapeIn * tape.height, box.maxY, "with the tape in, the light lies on the window, not past its foot")
        XCTAssertTrue(window.contains(CGPoint(x: box.midX, y: out * tape.height)), "with the tape out, the light does not rest on the window")
        var last = tapeIn
        for step in 1...10 {
            let now = RemediaTimeReelLight.place(slide: CGFloat(step) / 10)
            XCTAssertLessThan(now, last, "the light does not move up the window as the tape comes out, at step \(step) of 10")
            last = now
        }
        // A straight line, as the slide itself is: on one clock the two are in step at every moment.
        XCTAssertEqual(RemediaTimeReelLight.place(slide: 0.5), (tapeIn + out) / 2, accuracy: 0.0001, "halfway out, the light is not halfway up")
        XCTAssertEqual(RemediaTimeReelLight.place(slide: -2), tapeIn, "a tape cannot be further in than in")
        XCTAssertEqual(RemediaTimeReelLight.place(slide: 3), out, "a tape cannot be further out than out")
    }

    // MARK: The light in a tape's window: on the tape

    func test_onATape_theLightIsPartOfTheTape_cutToTheWindowThatComesOutFromUnderTheSleeve_andRestsAcrossIt() async throws {
        light(sweeps: true)
        let rest = try parts(of: restingCase(of: 1990)), held = try parts(of: heldCase(of: 1990))
        // That nothing is on its way is said of each half a second after it was laid out.
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertGreaterThan(held.tape.layer.transform.m42, 1, "premise: held, a tape has slid down out of its sleeve")
        XCTAssertEqual(rest.tape.layer.transform.m42, 0, "premise: at rest, a tape is in its sleeve")
        for (parts, out, how) in [(rest, false, "in"), (held, true, "out")] {
            let tape = parts.tape, glint = parts.cell.reelLight.glint
            XCTAssertFalse(tape.isHidden, "premise: a film of 1990 is kept on a tape")
            let pane = try XCTUnwrap(glint.superlayer, "the light is drawn nowhere")
            // It is part of the tape: it slides with the tape, and goes under the sleeve as the tape does.
            XCTAssertTrue(layers(in: tape.layer).contains { $0 === glint }, "tape \(how): the light is not part of the tape")
            XCTAssertLessThan(tape.layer.zPosition, parts.front.layer.zPosition, "premise: the tape lies behind the sleeve's face, which hides what is under it")
            // It is cut to the window, which lies on the tape where the tape's picture has it.
            let window = try XCTUnwrap((pane.mask as? CAShapeLayer)?.path, "tape \(how): the light is not cut to the window")
            XCTAssertTrue(pane.frame.insetBy(dx: -0.01, dy: -0.01).contains(tape.bounds) && tape.bounds.insetBy(dx: -0.01, dy: -0.01).contains(pane.frame),
                          "tape \(how): the light's window is not laid over the tape, at \(pane.frame) on \(tape.bounds)")
            XCTAssertEqual(window, RemediaTimeReelLight.window(in: pane.bounds), "tape \(how): the light is cut to something else than the tape's window")
            // With the tape out the window is clear of the sleeve, and with the tape in it is under it.
            let box = window.boundingBoxOfPath
            let top = tape.layer.position.y - tape.bounds.height / 2 + tape.layer.transform.m42, foot = parts.front.frame.maxY
            if out {
                XCTAssertGreaterThanOrEqual(top + box.minY, foot, "with the tape out, part of the window is still under the sleeve")
            } else {
                XCTAssertLessThanOrEqual(top + box.maxY, foot, "with the tape in, part of the window shows under the sleeve")
            }
            // Where the light lies.
            XCTAssertEqual(glint.position.y / tape.bounds.height, RemediaTimeReelLight.place(slide: out ? 1 : 0), accuracy: 0.0001,
                           "tape \(how): the light does not lie where the slide puts it")
            XCTAssertTrue((glint.animationKeys() ?? []).isEmpty, "tape \(how): a case that was simply laid out has its light on its way somewhere")
            let onWindow = points(of: glint).filter { window.contains($0) }
            if out {
                XCTAssertTrue(window.contains(glint.position), "with the tape out, the light does not rest on the window")
                let across = onWindow.map(\.x)
                XCTAssertLessThan(across.min() ?? .infinity, box.minX + 4, "with the tape out, the light does not reach the window's left side")
                XCTAssertGreaterThan(across.max() ?? -.infinity, box.maxX - 4, "with the tape out, the light does not reach the window's right side")
                XCTAssertLessThan(glint.bounds.height, box.height / 3, "the light is no narrow reflection: it is \(glint.bounds.height) points across on a window \(box.height) high")
                XCTAssertGreaterThan(glint.bounds.height, 2, "the light is too thin to be seen")
            } else {
                XCTAssertTrue(onWindow.isEmpty, "with the tape in, the light lies on the window: it would show there before it has passed across")
            }
        }
    }

    func test_asATapeComesIntoFocus_theLightPassesUpItsWindow_inTimeWithTheSlide_andNothingElseOnTheTapeMoves() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "with Reduce Motion the tape does not slide: it is simply out")
        light(sweeps: true)
        slowCases()
        let machine = try await machine(films: 1990...1994)
        defer { machine.close() }
        let parts = try parts(of: shownCase(0, in: machine))
        let glint = parts.cell.reelLight.glint, tall = parts.tape.bounds.height
        let tapeIn = RemediaTimeReelLight.place(slide: 0), out = RemediaTimeReelLight.place(slide: 1)
        XCTAssertEqual(glint.position.y / tall, tapeIn, accuracy: 0.0001, "at rest, with the tape in, the light is not past the window's foot")

        try await focus(parts.cell, in: machine.page)
        let slide = try XCTUnwrap(move(of: parts.tape.layer, "transform"), "premise: a tape slides out of its sleeve as its case comes into focus")
        let pass = try XCTUnwrap(move(of: glint, "position"), "the light does not pass across the window as the tape slides out: it is simply there")
        assertOneClock(pass, slide, "the light is on another clock than the tape's slide")
        XCTAssertEqual(Double((point(pass.fromValue)?.y ?? -1) / tall), Double(tapeIn), accuracy: 0.0001, "the light does not set out from past the window's foot")
        XCTAssertEqual(glint.position.y / tall, out, accuracy: 0.0001, "the light is not on its way to where it rests on the window")
        // The reels do not turn: on the tape, nothing but the tape's own slide and the light is on its way.
        let moving = layers(in: parts.tape.layer).flatMap { layer in
            (layer.animationKeys() ?? []).compactMap { (layer.animation(forKey: $0) as? CAPropertyAnimation)?.keyPath }
        }
        XCTAssertEqual(moving.sorted(), ["position", "transform"], "something else on the tape is on its way")

        // What is carried to the film's page is a true copy of the case as it is held: its light too.
        let carried = try self.parts(of: parts.cell.carried(held: true)), copy = carried.cell.reelLight.glint
        XCTAssertEqual(copy.position, glint.position, "the copy of a held tape has its light elsewhere than the tape")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue((copy.animationKeys() ?? []).isEmpty, "the copy is drawn as the tape is held: nothing on it is on its way")
        XCTAssertNotNil(move(of: glint, "position"), "premise: half a second on, the tape's own light is still on its way")

        // A case that is handed on to another film leaves nothing on its way.
        parts.cell.prepareForReuse()
        XCTAssertTrue((glint.animationKeys() ?? []).isEmpty, "a case handed on to another film still has its light on its way")
    }

    func test_aTapeThatSlidesBackMidway_takesTheLightBackWithIt_fromWhereTheTapeIs() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "with Reduce Motion the tape does not slide: it is simply out")
        light(sweeps: true)
        slowCases()
        let machine = try await machine(films: 1990...1994)
        defer { machine.close() }
        let parts = try parts(of: shownCase(0, in: machine))
        let glint = parts.cell.reelLight.glint, tall = parts.tape.bounds.height
        try await focus(parts.cell, in: machine.page)
        let full = parts.tape.layer.transform.m42
        XCTAssertGreaterThan(full, 1, "premise: in focus, a tape slides down out of its sleeve")
        try await wait("the tape is part of the way out") {
            let now = (parts.tape.layer.presentation()?.transform.m42 ?? full) / full
            return now > 0.1 && now < 0.9
        }

        // Focus leaves the case while its tape is still sliding out.
        try await focus(machine.dial, in: machine.page)
        let back = try XCTUnwrap(move(of: parts.tape.layer, "transform"), "premise: the tape slides back as focus leaves the case")
        let was = try XCTUnwrap((back.fromValue as? NSValue)?.caTransform3DValue, "premise: the tape slides back from where it is").m42 / full
        XCTAssertTrue(was > 0.05 && was < 0.95, "premise: the tape slid back from part of the way out, and was \(was) of the way")
        let pass = try XCTUnwrap(move(of: glint, "position"), "the light does not go back with the tape")
        XCTAssertEqual(Double((point(pass.fromValue)?.y ?? -1) / tall), Double(RemediaTimeReelLight.place(slide: was)), accuracy: 0.005,
                       "the light goes back from another place than the tape's slide has it, \(was) of the way out")
        assertOneClock(pass, back, "the light goes back on another clock than the tape")
        XCTAssertEqual(glint.position.y / tall, RemediaTimeReelLight.place(slide: 0), accuracy: 0.0001, "the light is not on its way back past the window's foot")
    }

    func test_whereNoLightIsToSweep_itLiesWhereItRests_asPartOfTheWindow_whileTheTapeStillSlides() async throws {
        light(sweeps: false)
        slowCases()
        let machine = try await machine(films: 1990...1994)
        defer { machine.close() }
        let parts = try parts(of: shownCase(0, in: machine))
        let glint = parts.cell.reelLight.glint, tall = parts.tape.bounds.height
        let rests = RemediaTimeReelLight.place(slide: 1)
        XCTAssertEqual(glint.position.y / tall, rests, accuracy: 0.0001, "with the tape in, the light does not lie where it rests on the window")

        // Half a second after each move of focus, a move of three seconds would still be under way: the tape's own is.
        try await focus(parts.cell, in: machine.page)
        try await Task.sleep(for: .milliseconds(500))
        if !UIAccessibility.isReduceMotionEnabled {
            XCTAssertNotNil(move(of: parts.tape.layer, "transform"), "premise: the tape still slides out of its sleeve")
        }
        XCTAssertTrue((glint.animationKeys() ?? []).isEmpty, "the light passes across the window all the same")
        XCTAssertEqual(glint.position.y / tall, rests, accuracy: 0.0001, "with the tape out, the light does not lie where it rests on the window")

        try await focus(machine.dial, in: machine.page)
        try await Task.sleep(for: .milliseconds(500))
        if !UIAccessibility.isReduceMotionEnabled {
            XCTAssertNotNil(move(of: parts.tape.layer, "transform"), "premise: the tape still slides back into its sleeve")
        }
        XCTAssertTrue((glint.animationKeys() ?? []).isEmpty, "the light passes back across the window all the same")
        XCTAssertEqual(glint.position.y / tall, rests, accuracy: 0.0001, "with the tape back in, the light has left the place it rests in")
    }

    // MARK: A case laid out again while it opens

    /// A layout pass poses a case anew, with no move. What is on its way to that very pose is left on its
    /// way: the lid and the tape by the case's own rule, and the light that goes with them by its own.
    func test_aCaseLaidOutAgainMidway_keepsItsLightOnItsWay_withItsLidOrItsTape() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "with Reduce Motion nothing is on its way")
        light(sweeps: true)
        slowCases()
        for (years, what) in [(2000...2004, "a disc case's lid"), (1990...1994, "a tape")] {
            let machine = try await machine(films: years)
            defer { machine.close() }
            let parts = try parts(of: shownCase(0, in: machine))
            let shade: CALayer = parts.tray.lidShadow.layer, glint: CALayer = parts.cell.reelLight.glint
            let isTape = years.upperBound < 1997
            let body = isTape ? parts.tape.layer : parts.lid.layer
            let lit: [(CALayer, String)] = isTape ? [(glint, "position")] : [(shade, "endPoint"), (shade, "opacity")]

            try await focus(parts.cell, in: machine.page)
            XCTAssertNotNil(move(of: body, "transform"), "premise: \(what) is on its way as its case comes into focus")
            // Where each of the light's moves sets out from.
            let setOut = lit.map { move(of: $0.0, $0.1)?.fromValue as? NSValue }

            // A third of a second into a move of three, the case is laid out again. By then the moves are
            // with the render server, which is when each is given the time it began at.
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertTrue(parts.cell.isFocused, "premise: a third of a second on, the case is still in focus")
            parts.cell.setNeedsLayout()
            parts.cell.layoutIfNeeded()
            let still = try XCTUnwrap(move(of: body, "transform"), "premise: laid out again midway, \(what) is still on its way")
            // Each of the light's moves is asked about, whatever became of the one before it.
            for ((layer, property), from) in zip(lit, setOut) {
                XCTAssertNotNil(from, "the light does not go with \(what) as its case comes into focus: its \(property) is simply there")
                guard let now = move(of: layer, property) else {
                    XCTFail("laid out again midway, \(what) is still on its way and the light no longer is: its \(property) is simply there")
                    continue
                }
                XCTAssertEqual(now.fromValue as? NSValue, from, "laid out again midway, the light set out anew: its \(property)")
                assertOneClock(now, still, "laid out again midway, the light is on another clock than \(what): its \(property)")
            }
        }
    }

    // MARK: The streak on a disc: the rule

    func test_theDiscsStreak_isNotDrawnUnderAShutLid_andTurnsAcrossTheLowerHalfAsTheLidOpens() {
        let shut = RemediaTimeDiscStreak.cast(opening: 0), opened = RemediaTimeDiscStreak.cast(opening: 1)
        XCTAssertEqual(shut.strength, 0, "a streak is drawn under a shut lid")
        XCTAssertGreaterThan(opened.strength, 0.15, "an open disc's streak is too faint to be seen")
        XCTAssertLessThan(opened.strength, 0.6, "an open disc's streak is not muted")
        XCTAssertNotEqual(shut.angle, opened.angle, "the streak does not move as the lid opens")
        for step in 0...10 {
            let cast = RemediaTimeDiscStreak.cast(opening: CGFloat(step) / 10)
            // Over the lower half of the disc only: the title, when there is no disc picture, is printed on its upper half.
            XCTAssertTrue(cast.angle > .pi / 2 + 0.3 && cast.angle < 3 * .pi / 2 - 0.3,
                          "at step \(step) of 10 the streak points at \(cast.angle), outside the disc's lower half")
        }
        // Straight lines, as the lid's own turn is: on one clock the two are in step at every moment.
        let half = RemediaTimeDiscStreak.cast(opening: 0.5)
        XCTAssertEqual(half.angle, (shut.angle + opened.angle) / 2, accuracy: 0.0001)
        XCTAssertEqual(half.strength, (shut.strength + opened.strength) / 2, accuracy: 0.0001)
        XCTAssertEqual(RemediaTimeDiscStreak.cast(opening: -1).angle, shut.angle, "a lid cannot be more than shut")
        XCTAssertEqual(RemediaTimeDiscStreak.cast(opening: 4).angle, opened.angle, "a lid cannot be more than open")
    }

    func test_theDiscsReflectiveSurface_isTheMirrorRing_clearOfTheCentreHole_andOfThePrintedLabel() {
        let disc = CGRect(x: 0, y: 0, width: 200, height: 200), middle = CGPoint(x: 100, y: 100)
        let surface = RemediaTimeDiscStreak.surface(in: disc)
        func at(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
            CGPoint(x: middle.x + radius * sin(angle), y: middle.y - radius * cos(angle))
        }
        for angle in stride(from: 0, to: 2 * CGFloat.pi, by: 0.3) {
            // The tray's spindle fills the hole out to 0.063 of the disc's width, its rim with it.
            XCTAssertFalse(surface.contains(at(14, angle)), "the streak can lie over the centre hole, at \(angle)")
            XCTAssertTrue(surface.contains(at(25, angle)), "the mirror ring is not part of the surface, at \(angle)")
            // The printed label begins where the ring ends, and goes out to the rim.
            XCTAssertFalse(surface.contains(at(40, angle)), "the streak can lie over the printed label, at \(angle)")
            XCTAssertFalse(surface.contains(at(95, angle)), "the streak can lie over the printed label, at \(angle)")
        }
    }

    func test_theStreaksColour_isTheDecadesWindowColour_muted() throws {
        let fifties = try XCTUnwrap(RemediaTimeDiscStreak.colour(decade: 1950), "the 1950s' window gives no colour")
        let noughties = try XCTUnwrap(RemediaTimeDiscStreak.colour(decade: 2000), "the 2000s' window gives no colour")
        XCTAssertNotEqual(fifties, noughties, "two decades with different windows give their discs one colour")
        // The window's own colour: its hue is the hue of the decade's sky.
        for decade in [1950, 1980, 2000, 2020] {
            let colour = try XCTUnwrap(RemediaTimeDiscStreak.colour(decade: decade))
            let sky = try XCTUnwrap(RemediaTimeSky(decade: decade).still.flatMap(RemediaPosterGlow.average(of:)))
            var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
            colour.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
            var skyHue: CGFloat = 0, skySaturation: CGFloat = 0, skyBrightness: CGFloat = 0
            UIColor(red: sky.red, green: sky.green, blue: sky.blue, alpha: 1)
                .getHue(&skyHue, saturation: &skySaturation, brightness: &skyBrightness, alpha: &alpha)
            XCTAssertEqual(hue, skyHue, accuracy: 0.02, "the \(decade)s' streak is of another hue than its window")
            XCTAssertLessThanOrEqual(saturation, 0.45, "the \(decade)s' streak is not muted")
            XCTAssertGreaterThan(brightness, 0.6, "the \(decade)s' streak is too dark to read as light on silver")
        }
    }

    // MARK: The streak on a disc: on the case

    func test_onADiscCase_theStreakIsOnTheDisc_cutToItsMirrorRing_inTheDecadesColour_andShowsOnlyWithTheLidOpen() throws {
        let rest = try parts(of: restingCase(of: 2003)), held = try parts(of: heldCase(of: 2003))
        for (parts, open) in [(rest, false), (held, true)] {
            let streak = parts.tray.discStreak.layer
            let disc = try XCTUnwrap(streak.superlayer, "the streak is drawn nowhere")
            XCTAssertTrue(layers(in: parts.tray.layer).contains { $0 === disc }, "the streak is not on the tray's disc")
            XCTAssertEqual(disc.cornerRadius, disc.bounds.width / 2, accuracy: 0.01, "premise: the disc is round")
            XCTAssertEqual(streak.bounds.size, disc.bounds.size, "the streak is not as large as the disc")
            XCTAssertEqual(streak.position, CGPoint(x: disc.bounds.midX, y: disc.bounds.midY), "the streak is not laid over the disc")
            let mask = try XCTUnwrap((streak.mask as? CAShapeLayer)?.path, "the streak is not cut to the disc's surface")
            XCTAssertEqual(mask, RemediaTimeDiscStreak.surface(in: streak.bounds), "the streak is cut to something else than the mirror ring")
            let cast = RemediaTimeDiscStreak.cast(opening: open ? 1 : 0)
            XCTAssertEqual(streak.opacity, cast.strength, accuracy: 0.0001, "lid \(open ? "open" : "shut"): the streak is not as strong as the lid's pose says")
            XCTAssertEqual(atan2(streak.transform.m12, streak.transform.m11), atan2(sin(cast.angle), cos(cast.angle)), accuracy: 0.0001,
                           "lid \(open ? "open" : "shut"): the streak does not point where the lid's pose says")
            let colour = try XCTUnwrap(RemediaTimeDiscStreak.colour(decade: 2000))
            XCTAssertTrue((streak.colors as? [CGColor] ?? []).contains { $0.alpha > 0.5 && same(UIColor(cgColor: $0), colour) },
                          "the streak is not in the 2000s' window colour")
        }
    }

    func test_asADiscCaseComesIntoFocus_theStreakTurnsWithTheLid_onTheLidsOwnClock_andTurnsBackFromWhereItStands() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "with Reduce Motion nothing is on its way")
        slowCases()
        let machine = try await machine(films: 2000...2004)
        defer { machine.close() }
        let parts = try parts(of: shownCase(0, in: machine))
        let streak = parts.tray.discStreak.layer
        XCTAssertEqual(streak.opacity, 0, "at rest, under its shut lid, the streak is drawn")
        try await focus(parts.cell, in: machine.page)
        let lid = try XCTUnwrap(move(of: parts.lid.layer, "transform"), "premise: a disc case's lid opens as the case comes into focus")
        let turn = try XCTUnwrap(move(of: streak, "transform"), "the streak does not turn with the lid: it is simply there")
        let strength = try XCTUnwrap(move(of: streak, "opacity"), "the streak does not come with the lid: it is simply there")
        assertOneClock(turn, lid, "the streak turns on another clock than the lid")
        assertOneClock(strength, lid, "the streak comes on another clock than the lid")

        let full = self.turn(parts.lid.layer.transform)
        try await wait("the lid is part of the way open") {
            let now = self.turn(parts.lid.layer.presentation()?.transform ?? parts.lid.layer.transform) / full
            return now > 0.1 && now < 0.9
        }
        try await focus(machine.dial, in: machine.page)
        let back = try XCTUnwrap(move(of: parts.lid.layer, "transform"), "premise: the lid turns back as focus leaves the case")
        let from = try XCTUnwrap((back.fromValue as? NSValue)?.caTransform3DValue)
        let stood = self.turn(from) / full
        let cast = RemediaTimeDiscStreak.cast(opening: stood)
        let returning = try XCTUnwrap(move(of: streak, "opacity"), "the streak does not turn back with the lid")
        XCTAssertEqual(number(returning.fromValue) ?? -1, cast.strength, accuracy: 0.03,
                       "the streak turns back from another strength than the lid's pose has, \(stood) of the way open")
        let turning = try XCTUnwrap(move(of: streak, "transform"), "the streak does not turn back with the lid")
        let at = try XCTUnwrap((turning.fromValue as? NSValue)?.caTransform3DValue)
        XCTAssertEqual(atan2(at.m12, at.m11), atan2(sin(cast.angle), cos(cast.angle)), accuracy: 0.05,
                       "the streak turns back from another place than where the lid stands, \(stood) of the way open")
        assertOneClock(turning, back, "the streak turns back on another clock than the lid")
        XCTAssertEqual(streak.opacity, 0, "the streak is not on its way back to a shut lid's")

        parts.cell.prepareForReuse()
        XCTAssertTrue((streak.animationKeys() ?? []).isEmpty, "a case handed on to another film still has its streak on its way")
    }

    func test_withReduceMotionOn_anOpenDiscsStreakIsSimplyThere_whereItSettles() async throws {
        let real = RemediaMotion.isReduced
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = real }
        RemediaMotion.isReduced = { true }
        slowCases()
        let machine = try await machine(films: 2000...2004)
        defer { machine.close() }
        let parts = try parts(of: shownCase(0, in: machine))
        let streak = parts.tray.discStreak.layer, opened = RemediaTimeDiscStreak.cast(opening: 1)
        try await focus(parts.cell, in: machine.page)
        XCTAssertTrue((streak.animationKeys() ?? []).isEmpty, "with Reduce Motion on, the streak is on its way somewhere")
        XCTAssertEqual(streak.opacity, opened.strength, accuracy: 0.0001, "with Reduce Motion on, the streak is not the settled pose's")
        XCTAssertEqual(atan2(streak.transform.m12, streak.transform.m11), atan2(sin(opened.angle), cos(opened.angle)), accuracy: 0.0001,
                       "with Reduce Motion on, the streak does not point where it settles")
    }

    // MARK: - What the tests read

    /// The parts of a case that the tests read, each found by what it is and not by where it stands in a list.
    private struct Parts {
        let cell: RemediaTimeCaseCell
        /// The half that opens, hinged at its left edge, and its face: a tape's sleeve.
        let lid: UIView, front: UIView
        let tape: UIView
        /// The half that holds the disc.
        let tray: RemediaTimeDiscTray
    }

    private func parts(of cell: RemediaTimeCaseCell) throws -> Parts {
        cell.layoutIfNeeded()
        let solid = try XCTUnwrap(cell.contentView.subviews.first { $0.layer is CATransformLayer }, "the case has no body")
        let lid = try XCTUnwrap(solid.subviews.first { $0.layer is CATransformLayer }, "the case has no lid")
        let front = try XCTUnwrap(lid.subviews.first { !($0 is RemediaTimeDiscTray) }, "the lid has no face")
        let tape = try XCTUnwrap(solid.subviews.first { $0 is UIImageView }, "the case has no tape")
        let tray = try XCTUnwrap(solid.subviews.compactMap { $0 as? RemediaTimeDiscTray }.first { $0.holdsDisc }, "the case has no tray")
        return Parts(cell: cell, lid: lid, front: front, tape: tape, tray: tray)
    }

    /// A case of a film of `year` as it stands on the shelf at rest, as large as the shelf has it.
    private func restingCase(of year: Int) -> RemediaTimeCaseCell {
        let cell = RemediaTimeCaseCell(frame: CGRect(x: 0, y: 0, width: 300, height: 409))
        cell.configure(JellyfinFixtures.mediaItem("film\(year)"), year: year)
        cell.layoutIfNeeded()
        return cell
    }

    /// The same case drawn as it is held in focus: its lid open, or its tape out of the sleeve.
    private func heldCase(of year: Int) -> RemediaTimeCaseCell {
        let cell = restingCase(of: year).carried(held: true)
        cell.layoutIfNeeded()
        return cell
    }

    /// How far a lid is turned about its hinge, whichever way.
    private func turn(_ transform: CATransform3D) -> CGFloat { abs(atan2(transform.m13, transform.m11)) }

    private func same(_ one: UIColor, _ other: UIColor) -> Bool {
        var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0), b = a
        one.getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
        other.getRed(&b.0, green: &b.1, blue: &b.2, alpha: &b.3)
        return abs(a.0 - b.0) < 0.01 && abs(a.1 - b.1) < 0.01 && abs(a.2 - b.2) < 0.01
    }

    private func layers(in layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers(in:)) }

    /// Places along the reflection, on both its long edges and down its middle, where they lie on the tape.
    private func points(of glint: CALayer) -> [CGPoint] {
        var places: [CGPoint] = []
        for down: CGFloat in [0, 0.5, 1] {
            for step in 0...80 {
                let on = CGPoint(x: glint.bounds.width * CGFloat(step) / 80, y: glint.bounds.height * down)
                places.append(glint.convert(on, to: glint.superlayer))
            }
        }
        return places
    }

    /// The move one property of a layer is on, if it is on one.
    private func move(of layer: CALayer, _ property: String) -> CABasicAnimation? {
        (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) as? CABasicAnimation }.first { $0.keyPath == property }
    }

    /// A move's clock: how long it takes, and its curve.
    private func clock(of move: CABasicAnimation) -> [Double] {
        var curve: [Double] = []
        for index in 0..<4 {
            var at: [Float] = [0, 0]
            move.timingFunction?.getControlPoint(at: index, values: &at)
            curve += at.map(Double.init)
        }
        return [move.duration] + curve
    }

    /// Two moves are on one clock: as long, on one curve, and begun together. Each is handed over in the
    /// same pass, so "together" is to the thousandth of a second, where a move begun at the screen's next
    /// update would be a sixtieth late.
    private func assertOneClock(_ move: CABasicAnimation, _ other: CABasicAnimation, _ why: String,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(clock(of: move), clock(of: other), why, file: file, line: line)
        XCTAssertEqual(move.beginTime, other.beginTime, accuracy: 0.002, why, file: file, line: line)
    }

    private func point(_ value: Any?) -> CGPoint? { (value as? NSValue)?.cgPointValue }

    private func number(_ value: Any?) -> Float? { (value as? NSNumber)?.floatValue }

    /// A case's lid and its tape are given three seconds to get to their places, where the app takes
    /// about half a second: what is under way is then still under way when a test looks, on a busy Mac.
    private func slowCases() {
        let real = RemediaMotion.timeMachineCaseOpen
        RemediaMotion.timeMachineCaseOpen = 3
        addTeardownBlock { @MainActor in RemediaMotion.timeMachineCaseOpen = real }
    }

    /// Whether the light passes across a tape's window is said by the test, not asked of the simulator's
    /// Dim Flashing Lights or of the app's word for Reduce Motion, which another test class may have left
    /// set: a test of the sweep is then never skipped quietly.
    private func light(sweeps: Bool) {
        let real = RemediaTimeReelLight.sweeps
        RemediaTimeReelLight.sweeps = { sweeps }
        addTeardownBlock { @MainActor in RemediaTimeReelLight.sweeps = real }
    }

    private typealias Machine = (page: RemediaTimeMachineViewController, shelf: UICollectionView, dial: RemediaTimeDial, close: () -> Void)

    /// The Time Machine on screen over a made-up library of one film for each of `years`, all of one
    /// decade, once its shelf holds them.
    private func machine(films years: ClosedRange<Int>) async throws -> Machine {
        let fake = FakeJellyfinServer()
        fake.respond("/Items/Filters", body: #"{"Years":[\#(years.map(String.init).joined(separator: ","))]}"#)
        let films = years.map { #"{"Id":"film\#($0)","Name":"Film \#($0)","Type":"Movie","ProductionYear":\#($0)}"# }
        fake.respond("/Items", body: #"{"Items":[\#(films.joined(separator: ","))],"TotalRecordCount":\#(films.count)}"#)
        let server = JellyfinProvider(serverID: "fixture", displayName: "Fixture", userID: "viewer",
                                      client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: fake.transport))
        let visible = [MediaLibrary(id: "visible", providerID: server.id, title: "Video", kind: .mixed)]
        let page = RemediaTimeMachineViewController(server: server, visibleLibraries: { visible }, isCurrentUser: { true })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        let close = { window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
        func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views(in:)) }
        let shelf: UICollectionView, dial: RemediaTimeDial
        do {
            shelf = try XCTUnwrap(views(in: page.view).compactMap { $0 as? UICollectionView }.first, "the Time Machine has no shelf")
            dial = try XCTUnwrap(page.view.subviews.compactMap { $0 as? RemediaTimeDial }.first, "the Time Machine has no dial")
        } catch {
            close()
            throw error
        }
        // Not the empty cases that stand in for films that are slow to come: those take no focus.
        try await wait("the shelf holds a case for each of the \(years.count) films") {
            shelf.layoutIfNeeded()
            let first = shelf.cellForItem(at: IndexPath(item: 0, section: 0)) as? RemediaTimeCaseCell
            return shelf.numberOfItems(inSection: 0) == years.count && first?.isAccessibilityElement == true
        }
        page.view.layoutIfNeeded()
        return (page, shelf, dial, close)
    }

    /// The case the shelf shows at `place`.
    private func shownCase(_ place: Int, in machine: Machine) throws -> RemediaTimeCaseCell {
        machine.shelf.layoutIfNeeded()
        return try XCTUnwrap(machine.shelf.cellForItem(at: IndexPath(item: place, section: 0)) as? RemediaTimeCaseCell,
                             "the shelf shows no case at place \(place)")
    }

    /// Focus on a case or on the dial, as a move of the remote leaves it there. The app's own window can
    /// take key back from a test's window a moment after that took it, and focus with it.
    private func focus(_ view: UIView, in page: RemediaTimeMachineViewController) async throws {
        try await wait("focus is on \(type(of: view))") {
            if !view.isFocused {
                if let window = page.view.window, !window.isKeyWindow { window.makeKey() }
                page.focus(view)
            }
            return view.isFocused
        }
    }

    private func wait(_ what: String, _ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), "never came about: \(what)")
    }
}
