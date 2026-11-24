// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLetterStrip.swift
//  Remedia
//
//  A fast scroll through a library sorted by title lands on its letters, so that in a list of
//  many titles a letter of the alphabet can be jumped to. About a second and a half into a
//  held Up or Down, tvOS hands focus to a hidden bar of its own. The library page takes that as the
//  start of a faster scroll and hides its A to Z strip for it. Remedia sends focus to the strip
//  instead, at the next letter that way (`RemediaLetterJump`). From there the strip is as it was:
//  each letter that takes focus moves the list to it, and Select, Left or Menu go back to the list.
//

import UIKit

@MainActor
enum RemediaLetterStrip {
    private final class State {
        /// The strip was asked for, and the page has not yet passed that on to tvOS.
        var isWaiting = false
        /// The tile focus came from: where it goes back to if the strip will not take it.
        weak var tile: UIView?
        /// The strip was asked for and did not take focus. It is not asked again.
        var isRefused = false
    }

    /// Keyed by the strip, so a page needs no property of its own.
    private static let states = NSMapTable<LibraryAlphabetBarView, State>.weakToStrongObjects()
    /// How long the strip gets to take focus. tvOS moves focus within a frame or two.
    private static let answerTime: TimeInterval = 0.15

    /// Call where the library list sees tvOS hand focus to its hidden bar. true when the letters
    /// take the fast scroll: the list must then start none of its own. false leaves it to the list:
    /// no letters (not sorted by title, a filter, the strip not up) or no letter left that way.
    /// `held` is the arrow being held, nil for a swipe; `centre` is the tile in the middle of the screen.
    static func takeFastScroll(_ context: UICollectionViewFocusUpdateContext, held: UIPress.PressType?, centre: IndexPath?,
                               index: LibraryAlphabetIndex?, strip: LibraryAlphabetBarView, page: UIViewController) -> Bool {
        guard let index, !strip.isHidden, strip.alpha > 0,
              let last = context.previouslyFocusedIndexPath, let centre, last.section == centre.section else { return false }
        let heading = RemediaLetterJump.heading(heldDown: held.map { $0 == .downArrow }, last: last.item, centre: centre.item)
        guard let stop = RemediaLetterJump.firstStop(from: last.item, heading: heading, in: index) else { return false }
        let state = states.object(forKey: strip) ?? State()
        states.setObject(state, forKey: strip)
        guard !state.isRefused else { return false }
        // From outside the strip, its entry letter is the only one focus can land on.
        strip.entryIndex = stop
        state.isWaiting = true
        state.tile = context.previouslyFocusedView
        // Asked through the page, which holds tvOS's bar: a request naming the strip is dropped
        // while focus sits outside it.
        page.setNeedsFocusUpdate()
        // Not proven on an Apple TV. If the strip does not take focus there, focus stays with the
        // list, and every fast scroll after this one is the list's own again.
        DispatchQueue.main.asyncAfter(deadline: .now() + answerTime) { [weak strip] in
            state.isWaiting = false
            guard let strip else { return }
            let focused = UIFocusSystem.focusSystem(for: strip)?.focusedItem as? UIView
            state.isRefused = focused?.isDescendant(of: strip) != true
        }
        return true
    }

    /// Call first in the page's `preferredFocusEnvironments`. Once, when a fast scroll has just
    /// asked for it: the strip, and after it the tile focus came from.
    static func claimFocus(_ strip: LibraryAlphabetBarView) -> [UIFocusEnvironment]? {
        guard let state = states.object(forKey: strip), state.isWaiting else { return nil }
        state.isWaiting = false
        return [strip] + (state.tile.map { [$0] } ?? [])
    }
}
