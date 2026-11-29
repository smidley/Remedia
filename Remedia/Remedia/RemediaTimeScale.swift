// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// How the scale beside the Time Machine's dial travels when the dial's stop changes. A place on the
/// scale is counted in stops: 4 is the fifth stop under the pointer, 4.5 is halfway to the sixth.
/// The scale goes on the knob's clock and curve: most of the way out, a little past, and back.
enum RemediaTimeScale {
    /// How far past its stop the scale goes, as a part of the way it came, and the part of the
    /// motion in which it gets there: the knob's own two numbers.
    static let overshoot: CGFloat = 0.045
    static let crest = 0.79
    /// The most the scale goes past its stop, in stops, however far it came.
    static let furthestPast: CGFloat = 0.12
    /// How many stops a scale with nowhere to come from (its first stops, years where decades stood) runs in over.
    static let runIn: CGFloat = 3
    /// How fast, in stops a second, the scale has to go before its stops streak, and the speed at which they streak most.
    static let streaks: ClosedRange<CGFloat> = 8...32

    struct Travel {
        let from, to: CGFloat
        let duration: TimeInterval

        /// Where the scale is `elapsed` seconds into the motion; at rest on its stop once the motion is over.
        func position(at elapsed: TimeInterval) -> CGFloat {
            guard elapsed < duration else { return to }
            let time = max(0, elapsed / duration)
            let past = to + max(-furthestPast, min(furthestPast, (to - from) * overshoot))
            // ponytail: the knob's two eases, drawn as a quadratic out and a smoothstep back; they differ
            // from Core Animation's curves by a point or two mid-way. Solve its Béziers if that ever shows.
            if time < crest {
                let left = CGFloat(1 - time / crest)
                return from + (past - from) * (1 - left * left)
            }
            let back = CGFloat((time - crest) / (1 - crest))
            return past + (to - past) * back * back * (3 - 2 * back)
        }
    }

    /// The motion from where the scale is to `stop`, or nil when it is simply to be there: with Reduce
    /// Motion, or when it is there already. One stop takes the knob's own time; a run through several
    /// stops takes a little longer, so the stops between can be seen to pass.
    static func travel(from shown: CGFloat, to stop: CGFloat, reduced: Bool) -> Travel? {
        let distance = abs(stop - shown)
        guard !reduced, distance > 0.001 else { return nil }
        return Travel(from: shown, to: stop, duration: distance > 1.001 ? RemediaMotion.timeMachineScaleRun : RemediaMotion.settle)
    }

    /// How far right of the pointer `stop` stands when the scale is at `position`: a later stop comes in from the right.
    static func offset(of stop: Int, at position: CGFloat, pitch: CGFloat) -> CGFloat { (CGFloat(stop) - position) * pitch }

    /// 1 for the stop under the pointer, which is the large amber one, down to 0 for a stop one away or more.
    static func emphasis(of stop: Int, at position: CGFloat) -> CGFloat { max(0, 1 - abs(CGFloat(stop) - position)) }

    /// How far the ruler's marks are moved: with the stops, but never by as much as their own pattern, which repeats.
    static func rulerShift(at position: CGFloat, pitch: CGFloat, period: CGFloat) -> CGFloat {
        let along = (position * pitch).truncatingRemainder(dividingBy: period)
        return -(along < 0 ? along + period : along)
    }

    /// 0 for a scale that moves slowly enough to be read, up to 1 for one whose stops only streak past.
    static func streak(atStopsPerSecond speed: CGFloat) -> CGFloat {
        max(0, min(1, (speed - streaks.lowerBound) / (streaks.upperBound - streaks.lowerBound)))
    }
}
