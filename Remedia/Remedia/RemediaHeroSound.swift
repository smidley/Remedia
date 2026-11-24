// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaHeroSound.swift
//  Remedia
//
//  The sound button of a top picture's row of buttons, between Info and Next: there while a title's
//  clips play, and it says whether they have their sound. A press unmutes or mutes them again, and
//  every clip starts muted.
//
//  The button is the row's own, `HeroButtonRowView.soundButton`. When it is there, what it says and
//  what a press does are the preview's to say (`RemediaHeroPreview`).
//

import UIKit

extension HeroButtonRowView {
    /// Whether the button is there: shown, and not on its way out.
    private var soundIsThere: Bool { !soundButton.isHidden && soundButton.isUserInteractionEnabled }

    /// `nil`: no button. Otherwise the button is there, and says whether sound is on.
    ///
    /// It comes and goes in `RemediaMotion.quick`: its fade, and the buttons after it making room.
    /// A button on its way out takes no focus and no press, and is hidden once it has faded.
    func remediaSound(_ on: Bool?) {
        let button = soundButton
        // The row is as wide as its buttons, so the room they make is its container's to lay out.
        let room = superview ?? self
        guard let on else {
            guard soundIsThere else { return }
            // Going while it holds focus, which is a top picture its preview has let go of (the preview
            // keeps a button in focus otherwise): focus goes to Play, which the row prefers, and at
            // once. Left to tvOS it gets there too, but not in the same turn (seen in a test, tvOS
            // 27.2; how much later was not measured), and until then focus is on a button that takes
            // no press.
            if button.isFocused {
                setNeedsFocusUpdate()
                updateFocusIfNeeded()
            }
            button.isUserInteractionEnabled = false
            // ponytail: one going at a time. Gone, back and gone again inside one fade hides the
            // button at the first fade's end, a moment early. A count of goings would mend it.
            RemediaMotion.animate(RemediaMotion.quick, { button.alpha = 0 }, done: {
                guard !button.isUserInteractionEnabled else { return }   // handed a state again meanwhile
                button.isHidden = true
                RemediaMotion.animate(RemediaMotion.quick) { room.layoutIfNeeded() }
            })
            return
        }
        let value = on ? String(localized: "On") : String(localized: "Off")
        func say() {
            button.accessibilityLabel = String(localized: "Sound")
            button.accessibilityValue = value
            button.setImage(UIImage(systemName: on ? "speaker.wave.2.fill" : "speaker.slash.fill"), for: .normal)
        }
        guard !soundIsThere else {
            if button.accessibilityValue != value { RemediaMotion.swap(in: button, say) }
            return
        }
        say()
        room.layoutIfNeeded()   // what else is pending is laid out first, so only the new room moves
        // One that is still fading out goes on from where it is. Never hidden or shown inside an
        // animation: a stack view counts those.
        if button.isHidden { (button.alpha, button.isHidden) = (0, false) }
        button.isUserInteractionEnabled = true
        RemediaMotion.animate(RemediaMotion.quick) {
            button.alpha = 1
            room.layoutIfNeeded()
        }
    }

    /// What a press of the sound button does. The handler given last is the one that runs.
    func remediaSoundPressed(_ pressed: @escaping @MainActor () -> Void) {
        soundButton.addAction(UIAction(identifier: .init("remedia.sound")) { _ in pressed() }, for: .primaryActionTriggered)
    }
}
