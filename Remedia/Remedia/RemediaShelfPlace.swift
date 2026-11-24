// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaShelfPlace.swift
//  Remedia
//
//  Continue Watching keeps the viewer's place when its row is updated after playback.
//
//  Back from a film or an episode, focus is on the card it was started from. A moment later the
//  servers are read again and the row is given its new titles: the episode's new line, its show's
//  next episode, the new order. The row took every card away to draw them again, the card in focus
//  among them, and tvOS then put focus on a card of its own choosing.
//
//  Now a row that is told its titles (a Continue Watching row, by `HomeSectionData.remediaTitles`)
//  keeps its cards while one of them has focus. Each card is given the title that now stands in
//  its place, in one dissolve of the row (`RemediaMotion.swap`; made at once with Reduce Motion),
//  and focus goes with its title: to that title's card wherever the row's order puts it, the row
//  moved no further than shows that card. The row's order is its own (`RemediaContinueWatching`:
//  by last watch, a show once), so the next episode of a show whose episode was just finished is
//  the row's first card, and the row is then at its start with focus there.
//
//  Focus follows the title of whatever card has it when the titles land, so an update that lands
//  late never pulls focus back to the title that was played: the viewer's own move since stands.
//  A title that has left the row (a finale, a show that fell out of it) hands focus to the card
//  that took its place, or to the row's last. A row with no card in focus is drawn again as
//  before.
//
//  Seen with the remote in a tvOS 27.2 simulator on 2026-11-22.
//  With a server late to answer, focus came back to the card the episode
//  was started from, in a row scrolled by three; when the titles landed the row dissolved once,
//  and focus was on its first card, the show's next episode, the row at its start: tvOS made the
//  move the row asked for, after a full-screen player had been presented over Home and dismissed.
//  With a fast server the titles landed before focus was back on the row: the row was drawn as
//  before the change, and tvOS put focus on its first card, the show's next episode all the same.
//  The tests' own page makes no focus move that code asks for once a page was presented over it
//  and dismissed, so the tests hold what the row asks for, and the move itself is walked. Where
//  tvOS does not make the move, focus stays on its place and the row shows that card.
//

import UIKit

nonisolated enum RemediaShelfPlace {
    /// Where focus belongs once a row's titles have changed under it: on the card of the title it
    /// was on, wherever that now stands, and for a title that has left the row on the card that
    /// took its place, or the row's last. `focused` is the card focus is on, among the titles the
    /// cards `were` showing. Nil when there is no such card, or no card left.
    static func focus<Title: Equatable>(on focused: Int, of were: [Title], now titles: [Title]) -> Int? {
        guard were.indices.contains(focused), !titles.isEmpty else { return nil }
        return titles.firstIndex(of: were[focused]) ?? min(focused, titles.count - 1)
    }
}

extension HomeSectionData {
    /// A Continue Watching row's titles as its cards are told apart, which is as the row lists
    /// them (`RemediaContinueWatching.listed`): a show once, so an episode by its show, and a film
    /// by itself. Nil for any other row, which is not told its titles and is drawn as before.
    var remediaTitles: [AnyHashable]? {
        kind == .continueWatching ? items.map { AnyHashable($0.grandparentRef ?? $0.ref) } : nil
    }
}

extension ShelfRowCell {
    /// Gives a row whose titles changed under a card in focus its new titles without taking that
    /// card away, and says whether it did. The cards `were` showing the first titles and are to
    /// show `titles`, which the row's count and its cards' provider are already of.
    ///
    /// False, with nothing done, for a row that is not told its titles, one with no card in focus,
    /// and one whose cards are not the ones it was told of: the caller draws it again.
    func remediaKeepPlace(from were: [AnyHashable]?, to titles: [AnyHashable]?) -> Bool {
        // ponytail: only while a card of the row has focus. Titles that land before focus is back on the row (a player
        // still on its way out) are drawn as before; keeping the place then would mean remembering the card it was started from.
        guard let were, let titles, let list = rowCollectionView,
              let focused = TileLongPress.focusedCell(in: list)?.item,
              let place = RemediaShelfPlace.focus(on: focused, of: were, now: titles)
        else { return false }
        // A batch on a list that still has a layout to do is a reload, which counts the row again. So the layout
        // first, and the count it leaves has to be the old titles' still.
        list.layoutIfNeeded()
        guard list.numberOfItems(inSection: 0) == were.count,
              collectionView(list, numberOfItemsInSection: 0) == titles.count
        else { return false }
        let kept = min(were.count, titles.count)
        func cards(_ places: Range<Int>) -> [IndexPath] { places.map { IndexPath(item: $0, section: 0) } }
        RemediaMotion.swap(in: list) {
            // With no motion of their own: a card that slid or grew inside the dissolve would be seen through it.
            UIView.performWithoutAnimation {
                list.performBatchUpdates({
                    list.deleteItems(at: cards(kept..<were.count))
                    list.insertItems(at: cards(kept..<titles.count))
                    list.reconfigureItems(at: cards(0..<kept))   // the cards stay, each given the title now in its place
                }, completion: nil)
                if place != focused {
                    self.prepareFocusRestore(on: place)   // the row moves no further than shows the card, and asks for focus there
                    self.updateFocusIfNeeded()
                    let held = TileLongPress.focusedCell(in: list)?.item
                    if held == place {
                        _ = self.preferredFocusEnvironments   // reading it spends what was asked: nothing stays armed for a later way into the row
                    } else if let held {
                        // ponytail: tvOS has not made the move. The app makes it, after a full-screen player over Home
                        // too (walked with the remote on 2026-11-22: the head of this file). The tests' own page makes
                        // none that code asks for once a page was presented over it and dismissed, whoever asks, though
                        // it spends what was asked; why is not known. This branch stays for wherever tvOS does not make
                        // the move: focus keeps its place, and the row shows the card that holds focus.
                        self.prepareFocusRestoreLayout(on: held)
                    }
                }   // a row left standing past a shorter list's end needs nothing: tvOS brings the list back inside it itself
            }
        }
        return true
    }
}
