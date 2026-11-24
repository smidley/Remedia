// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPageSound.swift
//  Remedia
//
//  The sound button of a film's or a show's own page: last on the row of buttons under the title,
//  after More, there while a clip plays behind the page, so that the sound of a trailer behind a
//  film's page can be switched on and off. It is the big picture's button (`RemediaHeroSound`)
//  on another row.
//
//  The page's row is the page's own and is built again for another title, so nothing here keeps a
//  button: it is found on the row each time. When it is there, what it says and what a press does are
//  the preview's to say (`RemediaHeroPreview`, made for a title's page).
//

import UIKit

@MainActor
enum RemediaPageSound {
    private static let id = "remedia.sound"

    /// The row's sound button, there or on its way out.
    private static func view(in row: UIStackView) -> FocusableActionButton? {
        row.arrangedSubviews.first { $0.accessibilityIdentifier == id } as? FocusableActionButton
    }

    /// The row's sound button, while it is there and not on its way out.
    static func button(in row: UIStackView) -> FocusableActionButton? {
        view(in: row).flatMap { $0.isUserInteractionEnabled ? $0 : nil }
    }

    /// Where a button that joins the row late goes (More, when the page folds its row), so that the
    /// sound button stays last.
    static func place(in row: UIStackView) -> Int {
        view(in: row).flatMap { row.arrangedSubviews.firstIndex(of: $0) } ?? row.arrangedSubviews.count
    }

    /// `nil`: no button. Otherwise the button is there, last on the row, and says whether sound is on.
    /// A press runs the handler given last.
    ///
    /// It comes and goes in `RemediaMotion.quick`. A button on its way out takes no focus and no
    /// press, and is off the row once it has faded.
    static func offer(_ on: Bool?, in row: UIStackView, pressed: @escaping @MainActor () -> Void) {
        guard let on else {
            guard let button = button(in: row) else { return }
            button.isUserInteractionEnabled = false
            RemediaMotion.animate(RemediaMotion.quick, { button.alpha = 0 }, done: {
                guard !button.isUserInteractionEnabled else { return }   // handed a state again meanwhile
                button.removeFromSuperview()
            })
            return
        }
        let value = on ? String(localized: "On") : String(localized: "Off")
        let glyph = on ? "speaker.wave.2.fill" : "speaker.slash.fill"
        if let button = view(in: row) {
            button.onPrimaryAction = { pressed() }
            if button.accessibilityValue != value {
                button.accessibilityValue = value
                RemediaMotion.swap(in: button) { button.setIcon(glyph) }
            }
            // One that was going comes back from where it is.
            if !button.isUserInteractionEnabled {
                button.isUserInteractionEnabled = true
                RemediaMotion.animate(RemediaMotion.quick) { button.alpha = 1 }
            }
            return
        }
        let button = FocusableActionButton.circle(systemImage: glyph)
        button.accessibilityIdentifier = id
        button.accessibilityLabel = String(localized: "Sound")
        button.accessibilityValue = value
        button.onPrimaryAction = { pressed() }
        button.alpha = 0
        // Never inside an animation: the carousel builds a card's row inside its own, where a stack
        // view would slide the new place in.
        UIView.performWithoutAnimation {
            row.addArrangedSubview(button)
            row.layoutIfNeeded()
        }
        RemediaMotion.animate(RemediaMotion.quick) { button.alpha = 1 }
    }
}
