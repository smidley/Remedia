// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLetterJump.swift
//  Remedia
//
//  A fast scroll through a list sorted by title goes by letter: it shows the list's letters, so
//  that in a list of many items the viewer can jump to a letter of the alphabet. The inherited
//  fast scroll runs such a list faster and faster with its letters hidden. This says which
//  letter the list goes to first.
//

import Foundation

nonisolated enum RemediaLetterJump {
    /// The way the list is moving: down towards its end, or up towards its start.
    enum Heading: Equatable, Sendable { case up, down }

    /// The letter to go to first from the title at `slot`, as its place in `index.entries`: going
    /// down the next letter, going up the start of the letter the title is under, or the letter
    /// before when the title is that start. nil when no letter is left that way.
    static func firstStop(from slot: Int, heading: Heading, in index: LibraryAlphabetIndex) -> Int? {
        switch heading {
        case .down: index.entries.firstIndex { $0.offset > slot }
        case .up: index.entries.lastIndex { $0.offset < slot }
        }
    }

    /// Which way the list was moving when the fast scroll began. A held arrow says so. A swipe
    /// sends no press, so then it is read from the screen: focus runs ahead of the tile in the
    /// middle of it, the `last` title in focus against the one at the `centre`.
    static func heading(heldDown: Bool?, last: Int, centre: Int?) -> Heading {
        if let heldDown { return heldDown ? .down : .up }
        return last < (centre ?? last) ? .up : .down
    }
}
