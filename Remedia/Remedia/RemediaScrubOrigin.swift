// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaScrubOrigin.swift
//  Remedia
//
//  A small hollow tick on the seek bar that says where the film is while a scrub is elsewhere.
//
//  A scrub is a look: nothing is asked of the film until Select. Back puts the scrub away and the film
//  is where it was, paused or playing. The bar as built (`PlayerProgressBarView`) said where that is
//  only for a scrub back past it, as the end of a lighter fill, and for a jog on the clickpad's ring,
//  as a hollow circle. For any other scrub ahead of the film nothing marked the place Back returns to.
//
//  Here a hollow tick stands on the track at the film's own time for as long as a scrub is open,
//  whichever way the scrub moves. A paused film's tick stays put. A film that plays on under its
//  scrub takes its tick with it, so the tick is always where Back leaves the film. The tick goes with
//  its scrub, however the scrub ends, and the next scrub has its own.
//
//  There is no tick while the needle stands on that place (a scrub begins there), none in a jog on the
//  ring, which has its circle, and none with no scrub open. At either end of the bar the tick is moved
//  inward so that all of it is on the bar.
//
//  Live TV's player draws on the same bar. A channel is scrubbed only while it is paused, so its tick
//  is where the paused picture is.
//
//  The tick is a view of the bar's own, inside the bar's width, that takes no press and no focus. It
//  is placed outright, in no animation, so nothing of it moves with Reduce Motion on or off.
//

import UIKit

nonisolated enum RemediaScrubOrigin {
    /// The tick: a little taller than the track of a scrub (18 pt), so it shows above and below the fill.
    static let size = CGSize(width: 6, height: 24)
    /// The white line the tick is drawn with.
    static let line: CGFloat = 2
    /// How far the needle's middle is from the film's place before the tick shows: the tick's half, the
    /// needle's half and two points between them.
    static let clear: CGFloat = 6

    /// The tick's frame in a bar `bar` wide whose track is centred on `centerY`, or nil where there is
    /// none. `film` is where the film is on the bar and `scrub` where the scrub is.
    static func frame(filmAt film: CGFloat, scrubAt scrub: CGFloat, centerY: CGFloat, in bar: CGFloat,
                      scrubbing: Bool, ring: Bool) -> CGRect? {
        guard scrubbing, !ring, bar >= size.width, abs(scrub - film) >= clear else { return nil }
        let left = min(max(film - size.width / 2, 0), bar - size.width)
        return CGRect(x: left, y: centerY - size.height / 2, width: size.width, height: size.height)
    }

    /// The tick's view, hidden until a scrub places it.
    @MainActor static func tick() -> UIView {
        let tick = UIView()
        tick.isUserInteractionEnabled = false
        tick.isAccessibilityElement = false
        tick.isHidden = true
        tick.layer.borderColor = UIColor.white.cgColor
        tick.layer.borderWidth = line
        tick.layer.cornerRadius = size.width / 2
        // The needle's own shadow, so the tick reads on a bright picture too.
        tick.layer.shadowColor = UIColor.black.cgColor
        tick.layer.shadowOpacity = 0.2
        tick.layer.shadowRadius = 2
        tick.layer.shadowOffset = .zero
        return tick
    }

    /// Puts `tick` at `frame`, or away when there is none, with no motion whatever animation the bar is in.
    @MainActor static func place(_ tick: UIView, at frame: CGRect?) {
        UIView.performWithoutAnimation {
            tick.isHidden = frame == nil
            if let frame { tick.frame = frame }
        }
    }
}
