// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaUpNextCard.swift
//  Remedia
//
//  The Up Next card is smaller and has no summary.
//
//  The card as built (`PostVideoOverlayView`) is a glass panel against the right edge that
//  slides in at the credits, 640 pt wide, with the next title's picture, its names, up to four
//  lines of its summary, its length and two buttons. With a summary of four lines it is 819 pt
//  tall, three quarters of the screen's height.
//
//  Here it is 480 pt wide and shows no summary. Its height follows what it holds, and its
//  picture is as wide as its content, so an episode's card is 611 pt tall. A name too long for
//  one line has a second, where one line cut it before: the narrower card has less room for
//  a name, and with no summary the name is all the card says of the title. Nothing else of the
//  card is changed.
//
//  480 is the narrowest at which its two buttons stand side by side in English. A button's words
//  are longer in German, French and Greek, and a row with no room cuts them short, so there the
//  card is as wide as its buttons need, and never wider than the card as built.
//
//  Nothing is animated here: the card slides and folds as `PostVideoOverlayView` has it.
//

import UIKit

enum RemediaUpNextCard {
    /// Whether the card shows the next title's summary. Hidden, not deleted: the label is still made.
    static let showsSummary = false
    /// The narrowest the card is, where the card as built is 640.
    static let narrowest: CGFloat = 480
    /// The lines the next title's name may take, where the card as built has one. The narrower card
    /// leaves a name 313 pt beside its number, about 23 letters, and one line cut a longer name.
    static let nameLines = 2

    /// The card's width: `narrowest`, or what its row of buttons needs where that is more, and
    /// never more than `atMost`. Both things the row can say are measured, with the card's own buttons,
    /// so the card is one width whether or not it is counting down. `words` is where the words
    /// are read from: the app's language, or a test's.
    @MainActor
    static func width(atMost: CGFloat, padding: CGFloat, gap: CGFloat, words: Bundle = .main) -> CGFloat {
        func row(_ play: String, dismissGlyph: String?) -> CGFloat {
            let (first, second) = (PostVideoButtonView(isPrimary: true), PostVideoButtonView(isPrimary: false))
            first.configure(title: play, systemImage: "play.fill")
            second.configure(title: String(localized: "Dismiss", bundle: words), systemImage: dismissGlyph)
            return [first, second].map { $0.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width }.reduce(gap, +)
        }
        // The words and glyphs of `PostVideoOverlayView.applyButtonState`: counting down, asking, and
        // offering a title he may also like (`RemediaAlsoLike.play`).
        let widest = max(row(String(localized: "Play Now", bundle: words), dismissGlyph: nil),
                         row(String(localized: "postVideo.playNext", defaultValue: "Play Next", bundle: words), dismissGlyph: "xmark"),
                         row(String(localized: "Play", bundle: words), dismissGlyph: "xmark"))
        return min(atMost, max(narrowest, widest.rounded(.up) + 2 * padding))
    }
}
