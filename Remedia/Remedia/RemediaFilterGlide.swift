// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaFilterGlide.swift
//  Remedia
//
//  A library's posters glide to their new places when its filter changes: a title that still
//  matches glides to its new place, and a title new to the screen fades in as the others settle.
//
//  The page empties its list to read it again under the new filter. Drawn at once, the emptied
//  list leaves nothing to follow: the posters are gone until the new list lands. So the list on
//  screen is held while the new one is read, drawn but taking no focus, for `wait` at most. A new
//  list that lands within it is drawn in one motion: a title both lists show starts where it stood
//  and glides to its place, tracked by the title and never by its place in the list, and a title
//  new to the screen fades in. A list that takes longer is drawn as before: the emptied list when
//  the wait is over, and its titles plainly when they land. With Reduce Motion on nothing is held
//  and nothing moves.
//
//  Every hold ends with the emptied list drawn, as a list always was before its new one: when the
//  wait is over, or as the new list lands, in the same pass, once the places of the titles on
//  screen are read. So no cell of the held list is kept for the new one. A place both lists have
//  keeps its name in the list, and a cell kept for it went on showing the old title past the new
//  list's first page, and took its new title with no word that it was handed on (a progress bar
//  then glided from the other title's length).
//
//  The page can be drawn again while its list is held: its rows and its collections land when
//  they land. Its own list is empty by then, so for as long as the hold lasts it draws the held
//  list's titles in its place (`heldItems`). Drawn with its own, the posters were gone before
//  they could glide, and the new list was then drawn plainly.
//
//  It is done on the list's own cells, by a transform and an alpha that end at none: no view lies
//  over a poster, and a cell's frame is its place in the new list from the first frame, so focus
//  and every press go by the new list. A title the new list leaves out is simply gone when the
//  list lands: fading it out would take a view laid over the list.
//

import UIKit

@MainActor
final class RemediaFilterGlide {
    /// What a title on screen does as its filter's new list is drawn.
    nonisolated enum Move: Equatable {
        /// It is where it was.
        case stays
        /// It was on screen in another place: it starts that far from its new place, and glides there.
        case glides(from: CGVector)
        /// It was not on screen: it fades in.
        case fadesIn
    }

    /// How long the list on screen is held for its filter's new list. A `var` only so that a test
    /// can lengthen it.
    static var wait = RemediaMotion.settle

    /// The rule for one title: it stands at `place` in the new list, and `before` says where each
    /// title on screen stood.
    nonisolated static func move(of title: MediaItemRef, at place: CGPoint, from before: [MediaItemRef: CGPoint]) -> Move {
        guard let was = before[title] else { return .fadesIn }
        let from = CGVector(dx: was.x - place.x, dy: was.y - place.y)
        return abs(from.dx) < 0.5 && abs(from.dy) < 0.5 ? .stays : .glides(from: from)
    }

    /// True while the list on screen is held for its filter's new list.
    private(set) var isHolding = false
    /// The held list's titles, place for place, for as long as it is held. The page draws its list
    /// from these meanwhile, whoever draws the page: its own list is empty while the new one is
    /// read, and a page drawn again with that (its rows or its collections land when they land)
    /// took the posters away before they could glide.
    private(set) var heldItems: [MediaItem]?
    /// What the last list drawn over a held one did with each title on screen. Tests read it.
    private(set) var last: [MediaItemRef: Move] = [:]
    private var waiting: Task<Void, Never>?
    /// Draws the emptied list, which the held one gives way to when its hold is over.
    private var emptied: (@MainActor () -> Void)?
    /// The held list's cells, which take no focus meanwhile.
    private let held = NSHashTable<UICollectionViewCell>.weakObjects()
    /// The cells of a glide that may still be under way.
    private let moving = NSHashTable<UICollectionViewCell>.weakObjects()

    /// A filter was chosen, and the page has emptied its list to read it again. True when the list
    /// on screen stays drawn for now: `emptied` then draws the emptied list when the hold is over,
    /// which is when the wait is, or as the new list lands (`places`). False when the page is to
    /// draw the emptied list at once, as it always did: with Reduce Motion on, or with no title on
    /// screen.
    func holds(_ list: UICollectionView, showing sections: [HomeSectionData], emptied: @escaping @MainActor () -> Void) -> Bool {
        release()
        last = [:]
        let onScreen = titles(in: list, showing: sections)
        guard !RemediaMotion.isReduced(), list.window != nil, !onScreen.isEmpty else { return false }
        isHolding = true
        heldItems = sections.first { $0.kind == .grid }?.items
        self.emptied = emptied
        // A poster that is about to change takes no focus: opened, it would be the old list's title,
        // and one the new list lacks would go from under the remote.
        for (cell, _) in onScreen {
            cell.isUserInteractionEnabled = false
            held.add(cell)
        }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(RemediaFilterGlide.wait))
            guard let self, !Task.isCancelled else { return }
            self.giveWay()
        }
        return true
    }

    /// A page of the list has landed and is about to be drawn. Where each title on screen stands,
    /// when the list on screen was held for it, and the held list then gives way to the emptied
    /// one; nil otherwise, and the page is drawn plainly.
    func places(in list: UICollectionView, showing sections: [HomeSectionData]) -> [MediaItemRef: CGPoint]? {
        guard isHolding else { return nil }
        // A glide still under way is ended where it lands, so each title is read in its place, and
        // each cell is handed on at rest.
        // ponytail: ended, not carried on. A second filter's list that lands within `settle` of the first
        // one's cuts that glide to its end before its own begins. Start each cell from its presentation
        // layer instead if the cut is ever seen.
        end()
        let places = Dictionary(titles(in: list, showing: sections).map { ($0.title, $0.cell.center) },
                                uniquingKeysWith: { first, _ in first })
        giveWay()
        return places
    }

    /// The page that landed has been drawn. Each title on screen that stood at `before` glides from
    /// there to its place, and each title new to the screen fades in, in one motion.
    func glide(from before: [MediaItemRef: CGPoint]?, in list: UICollectionView, showing sections: [HomeSectionData]) {
        let cells = stage(from: before, in: list, showing: sections)
        guard !cells.isEmpty else { return }
        RemediaMotion.animate {
            for cell in cells {
                cell.transform = .identity
                cell.alpha = 1
            }
        }
    }

    /// Puts each title's cell where its motion starts, and says which cells move. Nothing with no
    /// place to start from: the held list was gone from the screen, or no list was held.
    func stage(from before: [MediaItemRef: CGPoint]?, in list: UICollectionView, showing sections: [HomeSectionData]) -> [UICollectionViewCell] {
        guard let before, !before.isEmpty, !RemediaMotion.isReduced() else { return [] }
        list.layoutIfNeeded()
        for (cell, title) in titles(in: list, showing: sections) {
            let move = Self.move(of: title, at: cell.center, from: before)
            last[title] = move
            switch move {
            case .stays: continue
            case .glides(let from): cell.transform = CGAffineTransform(translationX: from.dx, y: from.dy)
            case .fadesIn: cell.alpha = 0
            }
            moving.add(cell)
        }
        return moving.allObjects
    }

    /// The glide under way is ended where it lands.
    func end() {
        for cell in moving.allObjects {
            cell.layer.removeAllAnimations()
            cell.transform = .identity
            cell.alpha = 1
        }
        moving.removeAllObjects()
    }

    /// The hold is over, and the held list gives way to the emptied one. Its cells take focus again
    /// first, so that they are handed on taking it.
    private func giveWay() {
        let emptied = self.emptied
        release()
        emptied?()
    }

    /// The hold is over: its cells take focus again, wherever the list has handed them on to.
    private func release() {
        waiting?.cancel()
        waiting = nil
        emptied = nil
        heldItems = nil
        isHolding = false
        for cell in held.allObjects { cell.isUserInteractionEnabled = true }
        held.removeAllObjects()
    }

    /// The list's titles on screen, each with its cell. A place whose title has not been read yet is none.
    private func titles(in list: UICollectionView, showing sections: [HomeSectionData]) -> [(cell: UICollectionViewCell, title: MediaItemRef)] {
        guard let grid = sections.firstIndex(where: { $0.kind == .grid }) else { return [] }
        return list.indexPathsForVisibleItems.compactMap { path -> (cell: UICollectionViewCell, title: MediaItemRef)? in
            guard path.section == grid, let item = sections[grid].items[safe: path.item], !item.isGridPlaceholder,
                  let cell = list.cellForItem(at: path) else { return nil }
            return (cell: cell, title: item.ref)
        }
    }
}
