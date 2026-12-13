// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaDetailRow.swift
//  Remedia
//
//  The buttons under a title, for fewer choices on screen but better choices at every step:
//  Play, Watched and More. The page gives every action a round icon of its own, five
//  in a row on a show. Remedia lets the page build its buttons, takes the ones it has a name for off
//  the row, and lists them by name behind More. Each still does what it did.
//

import UIKit

@MainActor
enum RemediaDetailRow {
    /// What a round button does, by the glyph the page draws on it: its name and its icon in More's
    /// list, both as the long-press menus have them. A button with any other glyph (Play, Watched)
    /// stays on the row.
    private static let known: [(glyph: String, name: String.LocalizationValue, icon: String)] = [
        ("shuffle", "Shuffle", "shuffle"),
        ("heart", "Add to Favorites", "heart"),
        ("heart.fill", "Remove from Favorites", "heart.slash"),
        ("text.page", "Details", "info.circle"),
        // A film or a show set aside to choose between (`RemediaShortlistMenu`): what a press does, by the glyph it shows.
        ("bookmark", "Add to Shortlist", "bookmark"),
        ("bookmark.fill", "Remove from Shortlist", "bookmark.slash"),
        ("square.stack", "Play Version", "square.stack"),
        ("tv", "Go to Show", "tv"),
        // The related map (`RemediaRelatedMapViewController`), on a film's or a show's page.
        (RemediaRelatedMapViewController.glyph, "Explore Related", RemediaRelatedMapViewController.glyph),
        // The seasons of a show the library has in part that Seerr can still be asked for (`RemediaRequest.offerMore`).
        (RemediaRequest.moreSeasonsGlyph, "Request More Seasons…", "plus"),
    ]
    private static let moreID = "remedia.more"

    /// Call where a page has built its row, and again when a button joins it late, as Versions does.
    /// Two or more named buttons go behind More. One stays as it is: a list of one would be a step
    /// with no choice in it.
    static func collapse(_ row: UIStackView) {
        let buttons = named(in: row)
        // A button in focus is never taken off the row: focus would land on Play, and the press
        // meant for the button would play the title. tvOS refuses to send focus to More instead,
        // because More does not hold it. This happens when Versions arrives while the page's one
        // other button is in focus.
        // ponytail: the row then keeps every button until the page is opened again. Fold it
        // on the next focus move if that is ever seen.
        let folds = buttons.count > 1 && (moreButton(in: row) != nil || !buttons.contains { $0.button.isFocused })
        // The carousel builds a card's row inside its own animation, where a stack view would go on
        // drawing the hidden buttons and shrink them away.
        UIView.performWithoutAnimation {
            for entry in buttons { entry.button.isHidden = folds }
            // More joins the row before the page's sound button, which stays last (`RemediaPageSound`).
            if folds, moreButton(in: row) == nil {
                row.insertArrangedSubview(makeMore(in: row), at: RemediaPageSound.place(in: row))
            }
        }
    }

    /// What More lists: the buttons `collapse` took off the row, left to right, each under its name.
    static func more(in row: UIStackView) -> [TileMenuAction] {
        guard let more = moreButton(in: row) else { return [] }
        return named(in: row).map { entry in
            TileMenuAction(title: entry.name, systemImage: entry.icon) {
                // A hidden button keeps its size, and the row parks it wherever. Here it answers from
                // More's place, so a list of its own (Play Version) opens where More's did.
                entry.button.center = more.center
                entry.button.onPrimaryAction?()
            }
        }
    }

    private typealias Named = (button: FocusableActionButton, glyph: String, name: String.LocalizationValue, icon: String)

    /// The row's buttons Remedia has a name for, left to right, by the glyph each shows now.
    private static func named(in row: UIStackView) -> [Named] {
        row.arrangedSubviews.compactMap { view in
            guard let button = view as? FocusableActionButton,
                  let image = button.subviews.lazy.compactMap({ ($0 as? UIImageView)?.image }).first,
                  // Two system symbols of one name are equal images.
                  let match = known.first(where: { UIImage(systemName: $0.glyph) == image })
            else { return nil }
            return (button, match.glyph, match.name, match.icon)
        }
    }

    private static func moreButton(in row: UIStackView) -> FocusableActionButton? {
        row.arrangedSubviews.first { $0.accessibilityIdentifier == moreID } as? FocusableActionButton
    }

    private static func makeMore(in row: UIStackView) -> FocusableActionButton {
        let more = FocusableActionButton.circle(systemImage: "ellipsis")
        more.accessibilityIdentifier = moreID
        more.accessibilityLabel = String(localized: "More")
        more.onPrimaryAction = { [weak more, weak row] in
            guard let more, let row,
                  let host = sequence(first: more as UIResponder, next: \.next)
                      .first(where: { $0 is UIViewController }) as? UIViewController
            else { return }
            // A list with no lines has nothing to focus, and so no way to close it.
            let lines = Self.more(in: row)
            guard !lines.isEmpty else { return }
            // The app's own menu, as on a long press. It runs its entrance from More.
            let list = TileMenuPopupViewController(sections: [lines], sourceFrame: more.convert(more.bounds, to: nil))
            host.topmostPresented.present(list, animated: false)
        }
        return more
    }
}
