// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaMotion.swift
//  Remedia
//
//  Remedia's own animations: subtle, the same everywhere, and never in the
//  way of moving around. Anything Remedia animates takes its timing from here. The focus and page
//  motion the app came with keep their own tuned numbers.
//

import UIKit

@MainActor
enum RemediaMotion {
    /// A tick, a badge, a highlight.
    static let quick: TimeInterval = 0.2
    /// A bar filling, content settling into place.
    static let settle: TimeInterval = 0.35

    /// The launch film's final push through the R, with Home appearing after the first beat.
    static let launchZoom: TimeInterval = settle * 2
    static let launchRevealDelay: TimeInterval = quick

    /// Staggered fall of Home, pressure venting, and the response of the observation window.
    static let timeMachineMelt = settle * 4
    static let timeMachineImpact = settle * 9
    static let timeMachineWarp = settle * 3

    static let timeMachineFlight = settle * 4
    /// How long the dial rests after its last click before the sky in the window follows it. A `var` only
    /// so that a test can shorten it.
    static var timeMachineSkySettle = settle + quick
    /// The beat between the new sky showing in the window and its light reaching the metal around it.
    static let timeMachineRimLag = quick
    static let timeMachineTickerPause = settle * 4
    static let timeMachineTickerSpeed: CGFloat = 72  // TV points per second
    /// A case's lid opening or its tape sliding out, with the light that goes with them.
    /// A `var` only so that a test can lengthen it and look at what is under way.
    static var timeMachineCaseOpen = settle + quick
    /// How long a decade's films may take to come before empty cases stand in for them on the shelf.
    /// A `var`, as the next two are, only so that a test can lengthen it and look at what is under way.
    static var timeMachineShelfWait = settle
    /// The dissolve in which a decade's cases, or the empty ones that stand in for them, take the shelf.
    static var timeMachineShelfSwap = quick
    /// A case's way from the shelf into its film's page, and the way back (`RemediaTimeCarry`).
    static var timeMachinePageOpen = quick * 2
    /// The dial's scale running through several stops at once: the knob's own motion and a little more.
    /// A `var` only so that a test can lengthen it and look at what is under way.
    static var timeMachineScaleRun = settle + quick
    static let timeMachineLampDip = settle * 3
    /// A segment of the year readout that switches off fades into the glass.
    static let timeMachineAfterglow = settle + quick
    static let timeMachineVentInterval = (settle * 19)...(settle * 34)
    static let timeMachineLampInterval = (settle * 15)...(settle * 38)

    /// Whether `animate` and `swap` make their change at once: tvOS's Reduce Motion, unless a test says otherwise.
    static var isReduced: () -> Bool = { UIAccessibility.isReduceMotionEnabled }

    /// Runs `changes` over `duration`, easing out. It never holds up the remote and starts from
    /// wherever the view is now. With Reduce Motion on, the change is made at once.
    /// `done` runs when the motion is over, or was cut short.
    static func animate(_ duration: TimeInterval = settle, _ changes: @escaping () -> Void, done: (() -> Void)? = nil) {
        guard !isReduced() else {
            changes()
            done?()
            return
        }
        UIView.animate(withDuration: duration, delay: 0,
                       options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState],
                       animations: changes) { _ in done?() }
    }

    /// A bar drawn in several pieces (the season line) fills as one bar. `changes` moves the
    /// front of every piece, and they all move in this one animation: on one clock and one
    /// curve, over the length of any other bar however far the front has to go.
    static func flow(_ changes: @escaping () -> Void, done: @escaping () -> Void) {
        animate(settle, changes, done: done)
    }

    /// What a view shows gives way to something else: `changes` makes the swap, and the old
    /// fades into the new. With Reduce Motion on, or off screen, the swap is simply made.
    static func swap(in view: UIView, over duration: TimeInterval = quick, _ changes: @escaping () -> Void) {
        guard !isReduced(), view.window != nil else { return changes() }
        UIView.transition(with: view, duration: duration,
                          options: [.transitionCrossDissolve, .curveEaseOut, .allowUserInteraction, .beginFromCurrentState],
                          animations: changes)
    }

    /// The key a `trace` runs under, so it can be stopped.
    static let traceKey = "remedia.trace"

    /// A short light runs once along `shape`'s path, from its start to its end, and is gone: over
    /// `settle`, on the one curve. `shape` is left showing nothing. With Reduce Motion on nothing runs.
    static func trace(_ shape: CAShapeLayer) {
        shape.strokeEnd = 0
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        // A piece a quarter of the path long; keyframes, so neither end leaves 0...1.
        let piece: Double = 0.25, lead = NSNumber(value: piece / (1 + piece)), tail = NSNumber(value: 1 / (1 + piece))
        let head = CAKeyframeAnimation(keyPath: "strokeEnd")
        head.values = [0, 1, 1]
        head.keyTimes = [0, tail, 1]
        let back = CAKeyframeAnimation(keyPath: "strokeStart")
        back.values = [0, 0, 1]
        back.keyTimes = [0, lead, 1]
        head.duration = settle
        back.duration = settle
        let run = CAAnimationGroup()
        run.animations = [head, back]
        run.duration = settle
        run.timingFunction = CAMediaTimingFunction(name: .easeOut)
        shape.add(run, forKey: traceKey)
    }

    // MARK: - Progress bars

    /// How a progress bar's fill gets to a new value.
    enum BarChange: Equatable {
        /// From empty, once the bar is on screen.
        case fillIn
        /// From the value it shows now.
        case glide
        /// At once.
        case snap
    }

    /// The one rule for every progress bar: its first value fills in, a new value on the same
    /// bar glides there, and a bar reused for another title while scrolling is simply there.
    static func barChange(hasShownValue: Bool, recycled: Bool, value: CGFloat) -> BarChange {
        if value <= 0 { return .snap }
        if !hasShownValue { return .fillIn }
        return recycled ? .snap : .glide
    }

    private final class BarState {
        var hasShownValue = false
        var recycled = false
        var target: CGFloat = 0
    }

    /// Keyed by the fill's width constraint, so a bar needs no property of its own.
    private static let bars = NSMapTable<NSLayoutConstraint, BarState>.weakToStrongObjects()

    /// Sets a bar's fill `width` to `value`, animated as `barChange` says. `track` is the view
    /// the fill sits in.
    static func fill(_ width: NSLayoutConstraint, to value: CGFloat, in track: UIView) {
        let state = bars.object(forKey: width) ?? BarState()
        bars.setObject(state, forKey: width)
        let change = barChange(hasShownValue: state.hasShownValue, recycled: state.recycled, value: value)
        state.recycled = false
        state.target = value
        state.hasShownValue = state.hasShownValue || value > 0
        switch change {
        case .snap:
            width.constant = value
        case .glide:
            animate { width.constant = value; track.layoutIfNeeded() }
        case .fillIn:
            // A new bar gets its value before it is on screen. Start empty, and fill on the
            // next turn of the run loop, when it is.
            width.constant = 0
            DispatchQueue.main.async { [weak width, weak track] in
                guard let width, state.target == value else { return }
                guard let track, track.window != nil else { width.constant = value; return }
                track.layoutIfNeeded()
                animate { width.constant = value; track.layoutIfNeeded() }
            }
        }
    }

    /// The bar's cell is being reused for another title: empty it, and let its next value snap.
    static func recycle(_ width: NSLayoutConstraint) {
        width.constant = 0
        let state = bars.object(forKey: width)
        state?.recycled = true
        state?.target = 0
    }
}
