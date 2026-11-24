// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonLineView.swift
//  Remedia
//
//  One episode's stretch of the season line: the line before its point, filled as far as the
//  episode is watched, the point, and the line after it. It sits in the episode's own cell, so
//  the points stay over their cards and the line moves with the rail. The stretches of
//  neighbouring cards meet half way across the gap between them and read as one line.
//
//  The line is one progress bar drawn in pieces, so it moves as one bar: one continuous flow,
//  not one for each episode. A stretch never animates by itself. It draws what it
//  will show and holds back what the line's front has not passed yet, and `RemediaSeasonLineFlow`
//  below moves the front of every stretch in one animation of the app's one rule
//  (`RemediaMotion.flow`). A line that arrives fills this way: the page opens, or the rail jumps
//  to another season. So does progress that changes while the page is open. A stretch on a card
//  the rail scrolls to is simply there.
//

import UIKit

final class RemediaSeasonLineView: UIView {
    private static let thickness: CGFloat = 4
    /// The point of a watched or next episode, and the smaller dot of any other.
    private static let pointSize: CGFloat = 26
    private static let dotSize: CGFloat = 14
    /// What the app's progress bars fill with, and the line still to watch.
    private static let filledColour = UIColor.white.withAlphaComponent(0.9)
    private static let unfilled = UIColor.white.withAlphaComponent(0.25)

    /// What the stretch shows, or is on its way to showing.
    private(set) var point = RemediaSeasonProgress.Point()

    /// Shows `point`. With `drawingIn` the stretch empties and waits for the flow that fills the
    /// line it is part of. Without it, a stretch that shows another episode than before is simply
    /// there, and a new value for the same episode moves there with the flow, from where the
    /// stretch is filled to now.
    func show(_ point: RemediaSeasonProgress.Point, drawingIn: Bool) {
        let arrives = drawingIn && !UIAccessibility.isReduceMotionEnabled
        let reused = isNew
        isNew = false
        guard arrives || point != self.point else { return }
        self.point = point
        if arrives {
            picture = point
            reveal(from: span.lowerBound, keeping: span.lowerBound)
            RemediaSeasonLineFlow.join(self)
        } else if reused || UIAccessibility.isReduceMotionEnabled || restingFill == shownFill {
            settle()
        } else {
            // Until the flow starts it keeps the picture it had.
            RemediaSeasonLineFlow.join(self)
        }
        apply()
    }

    /// The stretch's card is being reused for another episode.
    func recycle() {
        isNew = true
        settle()
        // A card handed on keeps no tick, not even one on its way out.
        isMarked = false
        focusTick.layer.removeAllAnimations()
        focusTick.alpha = 0
        focusTick.transform = Self.focusTickFolded
    }

    /// Whether the stretch's card holds focus: its tick grows down from the point, or folds back
    /// up into it. The ring of the episode to watch next stays where it is either way.
    func mark(_ focused: Bool) {
        guard focused != isMarked else { return }
        isMarked = focused
        RemediaMotion.animate(RemediaMotion.quick) { [focusTick] in
            focusTick.alpha = focused ? 1 : 0
            focusTick.transform = focused ? .identity : Self.focusTickFolded
        }
    }

    /// The line before the point and after it, and the point's own place on the line: what the
    /// stretch looks like with nothing filled.
    private let before = UIView()
    private let after = UIView()
    private let dot = UIView()
    /// What is filled, drawn over that: the two fills, and a watched episode's point and tick.
    private let filled = UIView()
    private let beforeFill = UIView()
    private let afterFill = UIView()
    private let disc = UIView()
    private let tick = UIImageView(image: UIImage(
        systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .heavy)))
    /// While the stretch waits for a flow or is in one, the filled parts show only through this:
    /// what the stretch keeps whatever the front does, and what the front has passed.
    private let passed = UIView()
    /// While the stretch's card holds focus, a short tick from the point down toward the card's
    /// still. It stays inside the strip over the card: a view over the card's frame
    /// would keep focus from it.
    let focusTick = UIView()
    private static let focusTickWidth: CGFloat = 3
    /// The tick folded up into its top, as it is while its card is not in focus.
    private static let focusTickFolded = CGAffineTransform(scaleX: 1, y: 0.01)
    private var isMarked = false
    private let kept = UIView()
    private let frontPassed = UIView()

    /// What the filled parts draw. It is `point`, except while progress runs back: then it is
    /// the fuller picture the stretch had, until the front has taken it away.
    private var picture = RemediaSeasonProgress.Point()
    /// True until the stretch shows an episode, and again once its card is reused.
    private var isNew = true
    /// Counts the times the stretch has been told what to hold back, so the end of a flow that
    /// another took over is ignored.
    fileprivate private(set) var turn = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        [before, after].forEach { $0.backgroundColor = Self.unfilled }
        [beforeFill, afterFill, disc].forEach { $0.backgroundColor = Self.filledColour }
        tick.tintColor = UIColor.black.withAlphaComponent(0.8)
        tick.sizeToFit()
        [beforeFill, afterFill, disc, tick].forEach(filled.addSubview)
        focusTick.backgroundColor = Self.filledColour
        focusTick.layer.cornerRadius = Self.focusTickWidth / 2
        // It grows down from its top, at the point.
        focusTick.layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        focusTick.alpha = 0
        focusTick.transform = Self.focusTickFolded
        [before, after, dot, focusTick, filled].forEach(addSubview)
        [kept, frontPassed].forEach {
            $0.backgroundColor = .black
            passed.addSubview($0)
        }
        apply()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaSeasonLineView is not Storyboard-backed") }

    /// Where a stretch in `state` has its line and its point, along this view's own x. The line
    /// runs half the gap past the card on each side, except at the two ends of a season.
    private func shape(of state: RemediaSeasonProgress.Point) -> RemediaSeasonFlow.Stretch {
        let overhang = BelowFoldCollectionView.episodeGap / 2
        let size = state.isWatched || state.isNext ? Self.pointSize : Self.dotSize
        return RemediaSeasonFlow.Stretch(
            start: state.startsLine ? 0 : -overhang, point: bounds.midX - size / 2...bounds.midX + size / 2,
            end: bounds.width + (state.endsLine ? 0 : overhang))
    }

    private func pointFrame(in shape: RemediaSeasonFlow.Stretch) -> CGRect {
        let size = shape.point.upperBound - shape.point.lowerBound
        return CGRect(x: shape.point.lowerBound, y: RemediaSeasonTimeline.lineCentre - size / 2, width: size, height: size)
    }

    /// Where the line starts and ends, in this view's own coordinates.
    var span: ClosedRange<CGFloat> { shape(of: point).start...shape(of: point).end }

    /// The episode's point, over the middle of its card.
    var pointFrame: CGRect { pointFrame(in: shape(of: point)) }

    /// How far along its own x the stretch is filled once it has come to rest.
    var restingFill: CGFloat { shape(of: point).filled(point) }

    /// How far it shows as filled right now: all of its picture, or as much as it keeps and the
    /// front has passed.
    var shownFill: CGFloat {
        let all = shape(of: picture).filled(picture)
        guard filled.mask != nil else { return all }
        let front = (frontPassed.layer.presentation() ?? frontPassed.layer).frame.maxX
        return min(all, max(kept.frame.maxX, front))
    }

    private func apply() {
        // A watched episode's point is filled over its place on the line. The next episode's is
        // a ring, and any other a dot.
        let ring = point.isNext && !point.isWatched
        dot.backgroundColor = point.isWatched ? Self.unfilled : (ring ? .clear : UIColor.white.withAlphaComponent(0.45))
        dot.layer.borderColor = Self.filledColour.cgColor
        dot.layer.borderWidth = ring ? 3 : 0
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // A page that opens lays its cards out inside an animation of its own. The line takes
        // no part in that one.
        UIView.performWithoutAnimation {
            let y = RemediaSeasonTimeline.lineCentre - Self.thickness / 2
            let base = shape(of: point)
            before.frame = CGRect(x: base.start, y: y, width: base.point.lowerBound - base.start, height: Self.thickness)
            after.frame = CGRect(x: base.point.upperBound, y: y, width: base.end - base.point.upperBound, height: Self.thickness)
            dot.frame = pointFrame(in: base)
            dot.layer.cornerRadius = dot.bounds.width / 2
            // From just under the point to just over the card. Bounds and centre, not the frame:
            // the tick may be folded.
            let top = dot.frame.maxY + 4
            focusTick.bounds = CGRect(x: 0, y: 0, width: Self.focusTickWidth,
                                      height: RemediaSeasonTimeline.lineHeight - 2 - top)
            focusTick.center = CGPoint(x: dot.frame.midX, y: top)

            // Filled up to the point as far as the episode is watched, and past it once it is.
            let drawn = shape(of: picture)
            let parts = drawn.parts(filledTo: drawn.filled(picture))
            filled.frame = bounds
            beforeFill.frame = CGRect(x: drawn.start, y: y, width: parts.before, height: Self.thickness)
            afterFill.frame = CGRect(x: drawn.point.upperBound, y: y, width: parts.after, height: Self.thickness)
            disc.frame = pointFrame(in: drawn)
            disc.layer.cornerRadius = disc.bounds.width / 2
            disc.isHidden = parts.point <= 0
            tick.center = disc.center
            tick.isHidden = disc.isHidden
        }
    }

    // MARK: The flow's side of it

    /// Everything of the filled parts up to `x`. It reaches further back than a screen is wide:
    /// the front of a line may be that far past this stretch, and must still cover all of it.
    private static func upTo(_ x: CGFloat) -> CGRect {
        CGRect(x: x - 4_000, y: 0, width: 4_000, height: RemediaSeasonTimeline.lineHeight)
    }

    /// The stretch shows its filled parts only up to `kept`, and up to the front, which starts at
    /// `front`. A stretch that gains draws what it will show. One that gives back keeps drawing
    /// what it had.
    fileprivate func reveal(from front: CGFloat, keeping kept: CGFloat, gaining: Bool = true) {
        turn &+= 1
        if gaining { picture = point }
        frontPassed.layer.removeAllAnimations()
        UIView.performWithoutAnimation {
            passed.frame = bounds
            self.kept.frame = Self.upTo(kept)
            frontPassed.frame = Self.upTo(front)
        }
        filled.mask = passed
        setNeedsLayout()
        layoutIfNeeded()
    }

    /// Where the front is, along this view's own x. Set inside the flow's animation.
    fileprivate var front: CGFloat {
        get { frontPassed.frame.maxX }
        set { frontPassed.frame = Self.upTo(newValue) }
    }

    /// Whether any of the stretch's line is on screen.
    fileprivate var isOnScreen: Bool {
        guard let window else { return false }
        let line = CGRect(x: span.lowerBound, y: 0, width: span.upperBound - span.lowerBound, height: bounds.height)
        return convert(line, to: nil).intersects(window.bounds)
    }

    /// The stretch comes to rest: it shows its point, with nothing held back.
    fileprivate func settle() {
        turn &+= 1
        picture = point
        frontPassed.layer.removeAllAnimations()
        filled.mask = nil
        setNeedsLayout()
    }
}

// MARK: - The flow

/// Moves the season line as one bar. The stretches that are to move wait here until their rail
/// is at rest, and then go together: one front, from the first place something changes to the
/// last, in a single animation. The arithmetic is `RemediaSeasonFlow`.
@MainActor
enum RemediaSeasonLineFlow {
    private struct Rest {
        weak var scroller: UIScrollView?
        let work: () -> Void
    }

    @MainActor
    private final class Frames: NSObject {
        @objc func tick() { RemediaSeasonLineFlow.start() }
    }

    private static let waiting = NSHashTable<RemediaSeasonLineView>.weakObjects()
    private static var rests: [Rest] = []
    private static var looking = false
    private static let frames = Frames()
    private static var everyFrame: CADisplayLink?

    /// `line` moves with the next flow of its rail.
    static func join(_ line: RemediaSeasonLineView) {
        waiting.add(line)
        look()
    }

    /// Runs `work` once `scroller` is at rest, before the stretches waiting for that go.
    static func atRest(of scroller: UIScrollView, _ work: @escaping () -> Void) {
        rests.append(Rest(scroller: scroller, work: work))
        look()
    }

    /// A stretch gets its value before it is on screen, and a jump is asked for before it starts.
    /// So what waits is looked at on the next turn of the run loop.
    private static func look() {
        guard !looking else { return }
        looking = true
        DispatchQueue.main.async {
            looking = false
            start()
        }
    }

    /// Starts what can start. A rail that a jump is still sliding is left for later, and looked
    /// at again on every frame until it rests.
    private static func start() {
        let asked = rests
        rests = []
        for rest in asked {
            if rest.scroller?.isScrollAnimating == true { rests.append(rest) } else { rest.work() }
        }

        var rails: [(rail: UIView, lines: [RemediaSeasonLineView])] = []
        var sliding = false
        for line in waiting.allObjects {
            let scroller = sequence(first: line as UIView, next: \.superview).lazy.compactMap { $0 as? UIScrollView }.first
            if line.window != nil, scroller?.isScrollAnimating == true {
                sliding = true
                continue
            }
            waiting.remove(line)
            // Not on screen: there is nothing to see, so it is simply there. The front runs
            // along the line that shows, and ends where that is last filled.
            guard let window = line.window, line.isOnScreen else {
                line.settle()
                continue
            }
            let rail: UIView = scroller ?? window
            if let index = rails.firstIndex(where: { $0.rail === rail }) {
                rails[index].lines.append(line)
            } else {
                rails.append((rail, [line]))
            }
        }
        for (rail, lines) in rails { flow(lines, along: rail) }

        if rests.isEmpty, !sliding {
            everyFrame?.invalidate()
            everyFrame = nil
        } else if everyFrame == nil {
            everyFrame = CADisplayLink(target: frames, selector: #selector(Frames.tick))
            everyFrame?.add(to: .main, forMode: .common)
        }
    }

    /// Moves `lines`, which share a rail, as one bar.
    private static func flow(_ lines: [RemediaSeasonLineView], along rail: UIView) {
        let places = lines.map { $0.convert(CGPoint.zero, to: rail).x }
        let travel = RemediaSeasonFlow.travel(from: zip(lines, places).map { $1 + $0.shownFill },
                                              to: zip(lines, places).map { $1 + $0.restingFill })
        var moving: [(line: RemediaSeasonLineView, turn: Int, end: CGFloat)] = []
        for (index, line) in lines.enumerated() {
            guard let travel, let span = travel.spans[index] else {
                line.settle()
                continue
            }
            line.reveal(from: travel.from - places[index], keeping: span.lowerBound - places[index],
                        gaining: travel.from < travel.to)
            moving.append((line, line.turn, travel.to - places[index]))
        }
        guard !moving.isEmpty else { return }
        RemediaMotion.flow({
            for piece in moving { piece.line.front = piece.end }
        }, done: {
            for piece in moving where piece.line.turn == piece.turn { piece.line.settle() }
        })
    }
}
