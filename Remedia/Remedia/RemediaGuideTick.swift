// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideTick.swift
//  Remedia
//
//  The time the Guide goes by when focus moves between channels, marked at the foot of its ruler.
//
//  Up and Down in the Guide do not land on whatever lies above or below. The grid keeps a time,
//  set by a move along a row (`Coordinator.anchorTime`), and lands on the programme that is on at
//  that time on the next channel, whatever its width. Nothing on screen said which time that is:
//  from a two-hour film, focus lands on the slot that is on when the film starts, however far to
//  the left of the film's middle that is, with no word of why.
//
//  - While focus moves Up or Down between channels, a fine tick stands at that time at the foot of
//    the ruler: the time the grid lands by (`Coordinator.clampedAnchor`: the time it keeps, never
//    before the Guide's clock and never outside the hours on screen). It is placed by the time and
//    by nothing of the programme in focus, so it stays where it is across programmes of any width.
//  - A move along a row changes the time, and puts the tick away at once: the time it stood on is
//    no longer the grid's. The next move Up or Down shows it at the new time. Focus that comes
//    into the grid from outside it (the pills, the corner picture) takes its time from where it
//    lands, and puts the tick away too.
//  - Focus that leaves the grid (Up to the pills, to the corner picture, to the sidebar) takes the
//    tick with it at once: none stands under a pill in focus, to fade there a second later.
//  - Once no move between channels has followed for `rest`, the tick fades.
//  - A move of the Guide's own to another channel (back from the player, onto the channel that
//    played) is no move Up or Down, and shows no tick.
//  - It is no mark of what is on now. The Guide shows that in its rows, as the lighter part of a
//    programme that has aired, and nothing in the ruler's band says it. The tick is white, ten
//    points tall, inside that band, and up only while focus moves between channels. With the grid
//    gone by its clock (a programme that is on), the tick stands at now, over where that light ends.
//
//  The tick is one small view inside the ruler (`TimeRulerView`), which the grid's layout already
//  pins over the rows and the ruler itself cuts off under the channel column. Its place is in the
//  ruler's own coordinates, where a time stays put however the grid is scrolled: so a move between
//  channels is one change of its frame when the time is another and none when it is the same, and
//  a scroll of the grid moves it with no work here. No cell is touched, the grid's layout is asked
//  to place nothing again, and nothing the Guide's page keeps is written. The ruler is laid out for
//  the tick once: the first time the tick is shown it is put into the ruler, which then lays itself
//  out one time, and all that does is make the ruler's cut again. The same where the grid has made
//  a new ruler.
//
//  In `EPGGuideView.swift`, each marked `// Remedia:`: the coordinator's `remediaTick`; two lines of
//  `didUpdateFocusIn`, one before its guard, for focus that leaves the grid, and one after the grid
//  has set its time; and a line of `shouldAllowVerticalMove`, where the grid turns tvOS's offer
//  down and puts focus on the programme at its time itself. That landing comes with no heading,
//  which is why the tick is shown where the move is steered.
//

import UIKit

/// The tick at the foot of the Guide's ruler, and when it shows.
@MainActor
final class RemediaGuideTick {
    // MARK: The rule

    /// Three points wide, as the Guide's other marks are (`RemediaGuidePlaying`'s outline), and ten
    /// tall: from under the line the ruler's words stand on to the ruler's foot, four points under
    /// its boxes.
    static let size = CGSize(width: 3, height: 10)

    /// How long the tick stays once focus has stopped moving between channels, before it fades:
    /// about a second, made of the app's own length. Each such move begins it again, so the tick
    /// stays up through a held arrow and through presses a second apart. A `var` only so that a
    /// test can shorten it, or lengthen it and look at what is up.
    static var rest: TimeInterval = RemediaMotion.settle * 3

    /// Where the tick stands for `time`, in the ruler's own coordinates. The ruler starts at the
    /// timeline's `start` and has `pointsPerMinute` points to a minute, as the grid under it has
    /// (`EPGLayout`). The tick starts at its time and lies to its right, on a whole point: so at the
    /// grid's left edge, where the ruler is cut off under the channel column, it is whole, and its
    /// edges are sharp.
    static func frame(at time: Date, from start: Date) -> CGRect {
        CGRect(x: (CGFloat(time.timeIntervalSince(start) / 60) * EPGTheme.pointsPerMinute).rounded(),
               y: EPGTheme.timelineHeight - size.height, width: size.width, height: size.height)
    }

    // MARK: The tick

    /// The one view. It is in the ruler the grid has, from the first time it is shown.
    let mark = UIView(frame: CGRect(origin: .zero, size: RemediaGuideTick.size))
    /// The fade that waits for focus to rest. A test reads whether one waits.
    private(set) var resting: DispatchWorkItem?

    init() {
        mark.backgroundColor = .white
        mark.layer.cornerRadius = Self.size.width / 2
        mark.layer.zPosition = 1   // over the ruler's boxes, also those it makes later, when its timeline grows
        mark.isUserInteractionEnabled = false
        mark.alpha = 0
    }

    /// Focus has moved to a programme of `grid`, and the grid has set the time it goes by. A move
    /// Up or Down from another channel shows the tick at `time`, that time. A move along the row,
    /// or a landing from outside the grid, puts it away: the grid has taken another time. A landing
    /// on another channel with no heading leaves the tick as it is: that is a move the grid
    /// steered, whose tick `show` put up as it was steered, or a move of the Guide's own.
    func moved(_ context: UICollectionViewFocusUpdateContext, to time: Date, in grid: UICollectionView, _ rows: EPGGuide.Coordinator) {
        guard let from = context.previouslyFocusedIndexPath?.section, from != context.nextFocusedIndexPath?.section else { return putAway() }
        if !context.focusHeading.isDisjoint(with: [.up, .down]) { show(at: time, in: grid, rows) }
    }

    /// Shows the tick at `time` in the ruler of `grid`, and begins its rest. `rows.parent` is the
    /// Guide as it now is.
    func show(at time: Date, in grid: UICollectionView, _ rows: EPGGuide.Coordinator) {
        guard let ruler = grid.supplementaryView(forElementKind: EPGLayout.kindTime, at: IndexPath(item: 0, section: 0)) else { return }
        if mark.superview !== ruler { ruler.addSubview(mark) }   // the first time, and when the grid has made its ruler again
        let place = Self.frame(at: time, from: rows.parent.timelineStart)
        if mark.frame != place { mark.frame = place }
        if mark.alpha != 1 { RemediaMotion.animate(RemediaMotion.quick) { [mark] in mark.alpha = 1 } }

        resting?.cancel()
        let fade = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.resting = nil
            RemediaMotion.animate { self.mark.alpha = 0 }
        }
        resting = fade
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rest, execute: fade)
    }

    /// The tick is gone at once, also one that is coming in or fading, and no fade is left waiting.
    /// The grid calls it too, where focus leaves it: `moved` is not told of that.
    func putAway() {
        resting?.cancel()
        resting = nil
        mark.layer.removeAllAnimations()
        mark.alpha = 0
    }
}
