// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaHoldArc.swift
//  Remedia
//
//  A held Select on a poster opens its menu, and nothing said so until the menu came.
//  While Select is held, a short arc traces the corner of the cover that the menu opens beside, and
//  is whole as the menu opens. A click is over before the arc begins: it shows nothing, and waits
//  for nothing. Let go early, the arc recedes; a focus move takes it away at once, and the next
//  poster is clean. With Reduce Motion on the corner is simply lit, once the same pause is over.
//
//  Select let go before the menu is a click, however long it was held, and the title opens: its
//  page flies in from a picture of the cover as it is on screen (`PreviewEntrySnapshot`), with
//  whatever of the arc is drawn by then. So the arc keeps to the end of the hold, and an ordinary
//  click, a slow one too, is over before it begins (`pause`).
//
//  Nothing is taken from anyone. The poster's cell hears of the press as any view in focus does
//  (`pressesBegan`, at the end of this file) and hands it on, so its list still opens the title at
//  a click and still opens the menu at a hold. No recognizer is added.
//
//  Known and left:
//  - The side is judged at the menu's narrowest width (`narrowestMenu`): in a language whose rows make the
//    menu wider than about 574 pt, a fourth-column poster's arc is on the right while its menu opens on the left.
//  - A poster on a playlist's page in move mode traces an arc, though a hold does nothing there.
//  - With Reduce Motion the corner is lit for the hold's last 0.2 s only: lit sooner, it would flash at every click.
//

import UIKit

@MainActor
enum RemediaHoldArc {
    // MARK: The times: the inherited hold's length, and one of the app's own two

    /// The arc is drawn over this: the shorter of the app's two lengths, which leaves the longer pause.
    static var trace: TimeInterval { RemediaMotion.quick }
    /// It begins this long after Select goes down, so that it is whole as the inherited hold opens
    /// the menu: two thirds of the hold, by which a click is over.
    static var pause: TimeInterval { max(0, TileLongPress.minimumPressDuration - trace) }

    // MARK: The line

    /// How far the line runs along each edge from the cover's corner.
    static let reach: CGFloat = 60
    /// How far inside the cover's edge it runs: clear of the edge, and of the badges in the corner.
    static let inset: CGFloat = 5
    static let width: CGFloat = 5

    /// The line, in a square `reach` a side whose top right corner is the cover's: along the top edge,
    /// round the corner beside the cover's own (`radius`), and down the side the menu opens beside.
    static func path(round radius: CGFloat) -> CGPath {
        let edge = reach - inset, turn = max(0, radius - inset)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: inset))
        path.addLine(to: CGPoint(x: edge - turn, y: inset))
        path.addArc(center: CGPoint(x: edge - turn, y: inset + turn), radius: turn,
                    startAngle: -.pi / 2, endAngle: 0, clockwise: false)
        path.addLine(to: CGPoint(x: edge, y: reach))
        return path
    }

    // MARK: Where a hold opens a menu

    /// Whether a held Select opens a menu for `item`, as its page builds one (`HomeViewController`'s
    /// `singleServerTileMenuSections`): none for a collection, which opens its page on Select, and none
    /// for a title no signed-in server holds (Seerr's). A playlist's rows depend on its page, so none is
    /// promised: where its menu does open, it opens as it always did, with no arc before it.
    static func opensMenu(_ item: MediaItem, onAServer: Bool) -> Bool {
        onAServer && item.kind != .collection && item.kind != .playlist
    }

    /// Whether the page opens a menu at a hold on `tile`. A shelf's page says so by listening
    /// (`onLongPressItem`: a title's Related row and a person's films do not), and a list's own tiles
    /// have the hold's recognizer on their list.
    static func listens(around tile: UIView) -> Bool {
        var list: UICollectionView?
        var view = tile.superview
        while let current = view {
            if let shelf = current as? ShelfRowCell { return shelf.onLongPressItem != nil }
            if list == nil { list = current as? UICollectionView }
            view = current.superview
        }
        let select = NSNumber(value: UIPress.PressType.select.rawValue)
        return list?.gestureRecognizers?.contains {
            ($0 as? UILongPressGestureRecognizer)?.allowedPressTypes.contains(select) == true
        } ?? false
    }

    // MARK: Which corner

    /// The narrowest a tile's menu is: `TileMenuPopupViewController`'s own number, by which the side is
    /// judged. A much wider menu would open on the left of one poster more.
    static let narrowestMenu: CGFloat = 440

    /// Whether the menu of the tile at `tile`, in its window's coordinates, opens on its left: the
    /// inherited placement's own answer. The menu grows out of its corner beside the tile's top corner
    /// on that side. Where it would run off the foot of the screen it grows from the corner under
    /// that one instead: its height decides that, which nobody knows before its rows are built, so the
    /// arc keeps to the top corner.
    static func menuOpensOnLeft(of tile: CGRect, in bounds: CGRect) -> Bool {
        TileMenuPlacement.place(panel: CGSize(width: narrowestMenu, height: 0), beside: tile, in: bounds).anchor.x == 1
    }

    // MARK: The poster's calls

    /// The covers whose title a hold opens a menu for. Kept here, so that a poster has no view for its
    /// arc until Select is first pressed on it.
    private static let offered = NSHashTable<UIView>.weakObjects()

    /// `tile` shows `item`, or nothing: whether a hold opens a menu for it is settled as the title is
    /// set. A tile that promises a menu no longer drops the arc of a hold under way.
    static func offer(_ item: MediaItem?, on tile: PosterCell) {
        let cover = tile.previewArtworkView
        if let item, opensMenu(item, onAServer: MediaProviderRegistry.shared.provider(for: item.ref.providerID) != nil) {
            offered.add(cover)
        } else {
            offered.remove(cover)
            arc(on: tile)?.drop()
        }
    }

    /// Select went down on `tile`.
    static func pressed(on tile: PosterCell) {
        let cover = tile.previewArtworkView
        guard offered.contains(cover), listens(around: tile) else { return }
        let onLeft = tile.window.map { menuOpensOnLeft(of: tile.convert(tile.bounds, to: nil), in: $0.bounds) } ?? false
        (arc(on: tile) ?? made(on: cover)).press(onLeft: onLeft)
    }

    /// Select came up on `tile`, or its press was taken: by the hold's recognizer, most often, as the
    /// menu opens.
    static func letGo(on tile: PosterCell) {
        arc(on: tile)?.release()
    }

    /// `tile`'s arc, once Select has been pressed on it.
    static func arc(on tile: PosterCell) -> View? {
        tile.previewArtworkView.subviews.lazy.compactMap { $0 as? View }.first
    }

    /// Who tells a poster's arc that focus moved: the app's own centre, unless a test says otherwise. The
    /// app the tests run in moves focus on its own pages, at times of its own.
    static var hearing = NotificationCenter.default

    private static func made(on cover: UIView) -> View {
        let arc = View(hearing: hearing)
        cover.addSubview(arc)
        return arc
    }

    // MARK: The arc

    /// A line round the top corner of the cover it sits on, drawn as Select is held. It sits on the
    /// cover, so it grows with the cover in focus and is cut where the cover is.
    final class View: UIView {
        /// The key its strokes run under.
        static let key = "remedia.hold"

        override class var layerClass: AnyClass { CAShapeLayer.self }
        private var line: CAShapeLayer { layer as! CAShapeLayer }
        /// The pause before the arc, or the moment it takes to recede.
        private var waiting: Task<Void, Never>?
        /// True from the moment the arc is on screen until it is let go.
        private(set) var isShowing = false

        /// `center` tells it that focus moved.
        init(hearing center: NotificationCenter) {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            isHidden = true
            line.fillColor = nil
            line.strokeColor = UIColor.white.cgColor
            line.lineWidth = RemediaHoldArc.width
            line.strokeEnd = 0
            // A dark edge of its own, so the white line reads on a bright cover too.
            line.shadowColor = UIColor.black.cgColor
            line.shadowOpacity = 0.9
            line.shadowRadius = 3
            line.shadowOffset = .zero
            center.addObserver(self, selector: #selector(focusMoved(_:)), name: UIFocusSystem.didUpdateNotification, object: nil)
        }

        required init?(coder: NSCoder) { fatalError() }

        /// Select went down: the arc takes the cover's top corner, on the left where the menu opens
        /// there, and waits out the pause.
        func press(onLeft: Bool) {
            drop()
            guard let cover = superview else { return }
            let reach = RemediaHoldArc.reach
            transform = .identity
            frame = CGRect(x: onLeft ? 0 : cover.bounds.width - reach, y: 0, width: reach, height: reach)
            transform = onLeft ? CGAffineTransform(scaleX: -1, y: 1) : .identity   // the same line, mirrored
            line.path = RemediaHoldArc.path(round: cover.layer.cornerRadius)
            waiting = Task { [weak self] in
                try? await Task.sleep(for: .seconds(RemediaHoldArc.pause))
                guard let self, !Task.isCancelled else { return }
                self.waiting = nil
                self.show()
            }
        }

        /// The pause is over: the arc is drawn to its end.
        func show() {
            isShowing = true
            isHidden = false
            line.strokeEnd = 1
            // With Reduce Motion the corner is simply lit, for as long as Select is held.
            guard !RemediaMotion.isReduced() else { return }
            line.add(stroke(from: 0, over: RemediaHoldArc.trace), forKey: Self.key)
        }

        /// Select came up, or the press was taken: the arc recedes. A click is over before the arc began,
        /// and leaves nothing.
        func release() {
            guard isShowing, !RemediaMotion.isReduced() else { return drop() }
            isShowing = false
            let drawn = line.presentation()?.strokeEnd ?? line.strokeEnd
            line.strokeEnd = 0
            line.add(stroke(from: drawn, over: RemediaMotion.quick), forKey: Self.key)   // in place of the stroke that drew it
            waiting = Task { [weak self] in
                try? await Task.sleep(for: .seconds(RemediaMotion.quick))
                guard let self, !Task.isCancelled else { return }
                self.drop()
            }
        }

        /// Focus has moved, or the cover is another title's: nothing is left, at once.
        func drop() {
            waiting?.cancel()
            waiting = nil
            isShowing = false
            line.removeAllAnimations()
            line.strokeEnd = 0
            isHidden = true
        }

        /// The line's end runs from `start` to where the line now ends, on the app's one curve.
        private func stroke(from start: CGFloat, over duration: TimeInterval) -> CABasicAnimation {
            let stroke = CABasicAnimation(keyPath: "strokeEnd")
            stroke.fromValue = start
            stroke.duration = duration
            stroke.timingFunction = CAMediaTimingFunction(name: .easeOut)
            return stroke
        }

        /// Select is held on the poster in focus, so a focus move anywhere is a move off it: the arc goes,
        /// and with it the arc of a hold still in its pause. Every poster once pressed hears every move,
        /// so one with nothing to drop does nothing.
        @objc private func focusMoved(_ note: Notification) {
            if !isHidden || waiting != nil { drop() }
        }
    }
}

// MARK: - The press

// UIKit hands a press to the view in focus, which is the poster's cell, and from there up to its list. Each
// of the three calls hands the press on as it came (`super`) and takes nothing: the list still opens the title
// when Select comes up, and its recognizer still opens the menu at a hold, taking the press as it does.
//
// Measured in a simulator (tvOS 27.2, a synthesized press), not on an Apple TV: a held Select reaches the cell as cancelled at
// +0.595 s, a millisecond after the list's hold recognizer begins, and nothing comes sooner: not the cancel at +0.4 s the guide
// tells of for UIKit's context menus. A click let go late (0.3 s, 0.5 s) reaches it as ended, right after the list's tap.
//
// PosterCell has none of the three itself. Should it gain one, the build stops here: the call then moves into
// the cell's own method, marked.
extension PosterCell {
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesBegan(presses, with: event)
        if presses.contains(where: { $0.type == .select }) { RemediaHoldArc.pressed(on: self) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesEnded(presses, with: event)
        if presses.contains(where: { $0.type == .select }) { RemediaHoldArc.letGo(on: self) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesCancelled(presses, with: event)
        if presses.contains(where: { $0.type == .select }) { RemediaHoldArc.letGo(on: self) }
    }
}
