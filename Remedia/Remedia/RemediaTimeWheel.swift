// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import GameController
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Observe absolute samples only during a touch on this dial. The player's
/// GameController callbacks remain its own. Straight strokes belong to normal tvOS navigation.
final class RemediaTimeWheel: UIGestureRecognizer {
    var rotate: ((Double, Double, Int) -> Void)?
    private var jog = ClickpadRingJog()
    private weak var pad: GCMicroGamepad?
    private var absoluteBeforeTouch = false
    struct Detents {
        private var remainder = 0.0
        mutating func advance(by turns: Double) -> Int {
            remainder += turns * 8
            let steps = Int(remainder)
            remainder -= Double(steps)
            return steps
        }
    }

    private var detents = Detents()

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        allowedPressTypes = []
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard view?.isFocused == true,
              let pad = GCController.controllers().first(where: { $0.extendedGamepad == nil && $0.microGamepad != nil })?.microGamepad
        else { state = .failed; return }
        self.pad = pad
        absoluteBeforeTouch = pad.reportsAbsoluteDpadValues
        pad.reportsAbsoluteDpadValues = true
        sample()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { sample() }

    private func sample() {
        guard let pad, !pad.buttonA.isPressed else { finish(); return }
        let x = pad.dpad.xAxis.value, y = pad.dpad.yAxis.value
        guard x != 0 || y != 0 else { return }
        if let delta = jog.feed(x: x, y: y, time: CACurrentMediaTime()) {
            state = state == .possible ? .began : .changed
            let steps = detents.advance(by: delta)
            rotate?(jog.fingerPosition ?? 0, delta, steps)
        } else if jog.classification == .swipe { state = .failed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish() }

    private func finish() { state = state == .possible ? .failed : .ended }

    override func reset() {
        super.reset()
        pad?.reportsAbsoluteDpadValues = absoluteBeforeTouch
        pad = nil
        jog.reset()
        detents = Detents()
    }
}
