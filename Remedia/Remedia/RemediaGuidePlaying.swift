// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuidePlaying.swift
//  Remedia
//
//  What is playing, made plain in the Guide, so that it is easy to find, click and go back to.
//  After Back from a channel the Guide keeps it playing in its top right corner, and
//  Select on that picture, or anywhere on the channel's row, takes it back full screen with no
//  new tune: that much the Guide did already. What Remedia adds:
//
//  - The corner picture in focus wears a white outline. Before, it was the picture a twenty-fifth
//    larger with a brighter hairline, which does not read from a sofa.
//  - The arrows reach the corner picture: Up from the row of pills goes to it. Nothing is over
//    the pills but the far right, and tvOS looks straight up, so only Menu from the grid went
//    there. Down from the picture went to the pills already. From the picture itself the arrows
//    go where they went before.
//  - The channel that plays in the corner is marked in the grid. Once focus had moved, nothing
//    in the grid said which channel was playing. The channel's programme that is on now, the one
//    Select takes back full screen, wears a white outline and a tag that says Watching, and the
//    channel's box wears the outline too. Where the programme's line has no room for the word,
//    the tag is a play glyph alone. And the row is lit: every programme of that channel's row is
//    a little brighter, and its box, so the channel still stands out when the grid has been
//    moved far on in time. The light is far short of the white card of the cell in focus.
//
//  In other files: `outline` in `LiveMiniPlayerView.didUpdateFocus`; `follow` in
//  `EPGGuide.updateUIView`, where the Guide is told what plays in its corner; and
//  `ProgramCellView.remediaMarkRow`, which says where a cell's tag goes, and `fit` in its
//  `applyClip`, so the light and its outline go round what shows of the cell. A cell and a
//  channel's box are dressed as they come on screen by the two delegate calls at the end of this
//  file, which the Guide's coordinator does not have: if it gains either, the build stops there.
//

import UIKit

@MainActor
enum RemediaGuidePlaying {
    /// How wide the corner picture's outline is while it has focus.
    static let focusOutline: CGFloat = 5

    /// The corner picture's edge, after `LiveMiniPlayerView` has set its own: a white outline in
    /// focus, and its own hairline at rest. It changes with the focus, as that edge does. The way up
    /// from the pills stands aside while the picture has focus.
    static func outline(_ picture: LiveMiniPlayerView, inFocus focused: Bool) {
        picture.layer.borderWidth = focused ? focusOutline : 1
        if focused { picture.layer.borderColor = UIColor.white.cgColor }
        (picture.superview as? EPGContainerView).map { openWayUp(in: $0, pictureInFocus: focused) }
    }

    /// Called each time the Guide is drawn again, which is when it is told what plays in its
    /// corner and when the clock moves on: the way up is open while a channel plays there, and
    /// what is on screen is marked for it. `rows.parent` is the Guide as it now is.
    static func follow(in guide: EPGContainerView, _ rows: EPGGuide.Coordinator) {
        openWayUp(in: guide)
        guard let grid = rows.collectionView else { return }
        for path in grid.indexPathsForVisibleItems {
            (grid.cellForItem(at: path) as? ProgramCellView).map { mark($0, at: path, rows) }
        }
        for path in grid.indexPathsForVisibleSupplementaryElements(ofKind: EPGLayout.kindChannel) {
            (grid.supplementaryView(forElementKind: EPGLayout.kindChannel, at: path) as? ChannelColumnView)
                .map { mark($0, at: path, rows) }
        }
    }

    // MARK: The mark in the grid

    /// Which programme of a channel's row is on at `now`: the one the Guide's Select reports
    /// (`didSelectItemAt`), so the mark is on the cell that Select takes back full screen.
    static func onNow(_ row: [UnifiedProgram], at now: Date) -> Int? {
        row.firstIndex { now >= $0.startTime && now < $0.endTime } ?? row.lastIndex { $0.startTime <= now }
    }

    /// Whether `row`'s channel is the one playing in the corner.
    private static func plays(_ row: Int, _ rows: EPGGuide.Coordinator) -> Bool {
        guard let playing = rows.parent.miniSession?.channel.id else { return false }
        return rows.sections[safe: row]?.id == playing
    }

    /// How much lighter the playing channel's row is than its neighbours: a little, far short of
    /// the white card of the cell in focus. The box's own dark panel lies over its light, so the
    /// box takes more to read the same.
    static let rowLight: CGFloat = 0.13
    static let boxLight: CGFloat = 0.2

    /// What a cell of the Guide wears for the channel that plays in the corner: nothing; the
    /// light of that channel's row; or the mark, which is the light with an outline, and the tag.
    enum Wear { case nothing, light, mark }

    /// Dresses `cell` for the programme at `path`: lit on the playing channel's row, marked where
    /// that programme is the one on now, and otherwise as the Guide made it.
    static func mark(_ cell: ProgramCellView, at path: IndexPath, _ rows: EPGGuide.Coordinator) {
        guard plays(path.section, rows) else { return wear(.nothing, cell) }
        wear(onNow(rows.programs[safe: path.section] ?? [], at: rows.parent.now) == path.item ? .mark : .light, cell)
    }

    /// Dresses `cell`. One that wears nothing is exactly as the Guide made it, also after it wore
    /// the light or the mark.
    static func wear(_ what: Wear, _ cell: ProgramCellView) {
        // The light: under the card, which is see-through at rest. The white card of focus covers it.
        if what == .nothing {
            light(in: cell)?.removeFromSuperview()
        } else if light(in: cell) == nil {
            let light = Edge()
            light.backgroundColor = UIColor(white: 1, alpha: rowLight)
            cell.contentView.insertSubview(light, at: 0)
            fit(cell)
        }
        light(in: cell)?.layer.borderWidth = what == .mark ? Edge.outline : 0

        // The tag: in the cell's second line.
        let row = cell.remediaMarkRow
        switch (what == .mark, ownTag(in: cell)) {
        case (false, nil):
            return   // its lines are as the Guide made them
        case (true, nil):
            let tag = Tag()
            row.addArrangedSubview(tag)
            // The tag reaches to where the cell's lines end, so it is as wide as the room its line has left.
            if let lines = row.superview {
                let reach = tag.trailingAnchor.constraint(equalTo: lines.trailingAnchor)
                reach.priority = UILayoutPriority(249)   // under the hold every word of the line has on its own width
                reach.isActive = true
            }
        case (false, let tag?):
            row.removeArrangedSubview(tag)
            tag.removeFromSuperview()
        case (true, _?):
            break
        }
        row.isHidden = row.arrangedSubviews.allSatisfy(\.isHidden)   // the cell's own rule, the tag counted
        ownTag(in: cell)?.dress(inFocus: cell.isFocused)
    }

    /// Dresses the box of a channel, or takes its dress off: a light under the box's own panel and
    /// logo, and the outline over them.
    static func mark(_ box: ChannelColumnView, at path: IndexPath, _ rows: EPGGuide.Coordinator) {
        let on = plays(path.section, rows)
        if on, !box.subviews.contains(where: { $0 is Edge }) {
            let place = box.bounds.insetBy(dx: EPGTheme.cellSpacing, dy: 0)   // the box inside its column
            let light = Edge(frame: place)
            light.backgroundColor = UIColor(white: 1, alpha: boxLight)
            box.insertSubview(light, at: min(1, box.subviews.count))   // over the column's backing, under the logo's panel
            let outline = Edge(frame: place)
            outline.layer.borderWidth = Edge.outline
            box.addSubview(outline)
            [light, outline].forEach { $0.autoresizingMask = [.flexibleWidth, .flexibleHeight] }
        }
        box.subviews.filter { $0 is Edge }.forEach { $0.isHidden = !on }
    }

    /// The Guide cuts a cell where the channel column begins, and where the row of times does: a
    /// programme that began before the grid's left edge shows only what is left of its cell, which
    /// is the usual state of a programme that is on now. The light, and the outline on it, go
    /// round what shows. Round the whole card the outline had no left side there. The cell calls
    /// this each time it sets its cut (`applyClip`), which is a mask on its content view:
    /// the light is in that view, under the card, and is placed by this alone, so it never waits
    /// on the card's own layout.
    static func fit(_ cell: ProgramCellView) {
        guard let light = light(in: cell) else { return }
        light.frame = (cell.contentView.layer.mask as? CAShapeLayer)?.path?.boundingBoxOfPath ?? cell.bounds
    }

    /// The light on `cell`, while it is a cell of the playing channel's row. Its border is the
    /// mark's outline.
    static func light(in cell: ProgramCellView) -> UIView? { cell.contentView.subviews.first { $0 is Edge } }

    static func isLit(_ cell: ProgramCellView) -> Bool { light(in: cell) != nil }

    /// The mark's tag in `cell`, while the cell is marked.
    static func tag(in cell: ProgramCellView) -> UILabel? { ownTag(in: cell)?.pill }

    /// Whether `cell` shows the mark: its tag, in a line that is shown.
    static func isMarked(_ cell: ProgramCellView) -> Bool { ownTag(in: cell)?.superview?.isHidden == false }

    static func isMarked(_ box: ChannelColumnView) -> Bool {
        box.subviews.contains { $0 is Edge && !$0.isHidden && $0.layer.borderWidth > 0 }
    }

    static func isLit(_ box: ChannelColumnView) -> Bool {
        box.subviews.contains { $0 is Edge && !$0.isHidden && $0.backgroundColor != nil }
    }

    private static func ownTag(in cell: ProgramCellView) -> Tag? {
        cell.remediaMarkRow.arrangedSubviews.first { $0 is Tag } as? Tag
    }

    /// A box with the corners every box of the Guide has. With a fill it is the light of the
    /// playing channel's row; with a border, the mark's outline, three points of white.
    private final class Edge: UIView {
        static let outline: CGFloat = 3

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            layer.cornerRadius = EPGTheme.columnCorner
            layer.cornerCurve = .continuous
            layer.borderColor = UIColor(white: 1, alpha: 0.92).cgColor
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    }

    /// The mark's tag: a play glyph and a word, white with dark words on a cell at rest, and the
    /// other way round on the white card of the cell in focus. The word is the one the player's
    /// Channels pane has for the channel that is on, in capitals as the Guide's NEW and LIVE are.
    ///
    /// The tag is as wide as the room its line has left, and says the word where the word fits
    /// there. Where it does not, it is the glyph alone. A programme in its last half hour has
    /// little room, and its line may say an episode and NEW or LIVE already. The room is not the
    /// cell's width: a programme that began before the grid's left edge keeps its words in view,
    /// in what is left of its cell, so the room changes as the grid is moved in time. The line
    /// does the measuring: the tag holds on to the glyph's width alone, and takes what is over.
    ///
    /// A cell is told of focus in its own `applyFocus`: the tag listens, and takes no line there.
    private final class Tag: UIView {
        let pill = PaddingLabel()
        private var wordWidth: CGFloat = 0
        private var glyphSize = CGSize.zero
        private var saysWord = false
        private var inFocus = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            pill.insets = UIEdgeInsets(top: 3, left: 7, bottom: 3, right: 8)
            pill.layer.cornerRadius = 5
            pill.layer.cornerCurve = .continuous
            pill.clipsToBounds = true
            addSubview(pill)
            pill.attributedText = Self.words(word: true, ink: .white)
            wordWidth = pill.intrinsicContentSize.width
            pill.attributedText = Self.words(word: false, ink: .white)
            glyphSize = pill.intrinsicContentSize
            // It takes the room the line's own words leave, and gives way only to NEW or LIVE.
            setContentHuggingPriority(UILayoutPriority(1), for: .horizontal)
            setContentCompressionResistancePriority(UILayoutPriority(999), for: .horizontal)
            dress()
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override var intrinsicContentSize: CGSize { glyphSize }

        override func layoutSubviews() {
            super.layoutSubviews()
            let word = bounds.width >= wordWidth
            if word != saysWord {
                saysWord = word
                dress()
            }
            pill.frame = CGRect(x: 0, y: 0, width: saysWord ? wordWidth : glyphSize.width, height: bounds.height)
            pill.isHidden = bounds.width < glyphSize.width - 0.5   // no room for the glyph either
        }

        func dress(inFocus: Bool) {
            self.inFocus = inFocus
            dress()
        }

        private func dress() {
            pill.attributedText = Self.words(word: saysWord, ink: inFocus ? .white : UIColor(white: 0.08, alpha: 1))
            pill.backgroundColor = inFocus ? UIColor(white: 0.08, alpha: 1) : UIColor(white: 1, alpha: 0.94)
        }

        private static func words(word: Bool, ink: UIColor) -> NSAttributedString {
            let glyph = NSTextAttachment()
            glyph.image = UIImage(systemName: "play.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold))?
                .withTintColor(ink, renderingMode: .alwaysOriginal)
            let words = NSMutableAttributedString(attachment: glyph)
            if word { words.append(NSAttributedString(string: " " + String(localized: "Watching").uppercased(with: .current))) }
            words.addAttributes([.font: UIFont.systemFont(ofSize: 15, weight: .bold), .foregroundColor: ink],
                                range: NSRange(location: 0, length: words.length))
            return words
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            NotificationCenter.default.removeObserver(self, name: UIFocusSystem.didUpdateNotification, object: nil)
            guard window != nil else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(focusMoved), name: UIFocusSystem.didUpdateNotification,
                                                   object: nil)
        }

        @objc private func focusMoved(_ note: Notification) {
            guard let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext else { return }
            var cell = superview
            while let view = cell, !(view is ProgramCellView) { cell = view.superview }
            guard let cell else { return }
            if context.nextFocusedView === cell {
                dress(inFocus: true)
            } else if context.previouslyFocusedView === cell {
                dress(inFocus: false)
            }
        }
    }

    // MARK: The way up from the pills

    private static let wayUpName = "RemediaGuidePlaying.wayUp"

    private static func picture(in guide: EPGContainerView) -> LiveMiniPlayerView? {
        guide.subviews.compactMap { $0 as? LiveMiniPlayerView }.first
    }

    /// The way up is open while a channel plays in the corner and its picture does not have focus.
    /// From the picture itself the arrows go where they went before: a way that led back to
    /// the picture would stand between it and whatever is to its left.
    private static func openWayUp(in guide: EPGContainerView, pictureInFocus: Bool? = nil) {
        wayUp(in: guide).isEnabled = picture(in: guide).map { !$0.isHidden && !(pictureInFocus ?? $0.isFocused) } ?? false
    }

    /// The focus guide over the row of pills, made once: from the page's left edge to just short
    /// of the corner picture, and as tall as the band the picture stands in. Its numbers are the
    /// Guide's own (`EPGTheme`), which is where `EPGContainerView` puts the picture and the pills.
    private static func wayUp(in guide: EPGContainerView) -> UIFocusGuide {
        if let made = guide.layoutGuides.first(where: { $0.identifier == wayUpName }) as? UIFocusGuide { return made }
        let way = UIFocusGuide()
        way.identifier = wayUpName
        way.isEnabled = false
        guide.addLayoutGuide(way)
        way.preferredFocusEnvironments = picture(in: guide).map { [$0] } ?? []
        NSLayoutConstraint.activate([
            way.topAnchor.constraint(equalTo: guide.topAnchor),
            way.heightAnchor.constraint(equalToConstant: EPGTheme.infoBarHeight),
            way.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            way.trailingAnchor.constraint(equalTo: guide.trailingAnchor,
                                          constant: -(EPGTheme.pageMargin + EPGTheme.miniPlayerSize.width + 20)),
        ])
        return way
    }
}

// Not in `EPGGuideView.swift`: its coordinator has neither call. A cell and a channel's
// box are drawn for whatever comes on screen, so each is marked, or has its mark taken off, here.
extension EPGGuide.Coordinator {
    @objc(collectionView:willDisplayCell:forItemAtIndexPath:)
    func collectionView(_ grid: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? ProgramCellView).map { RemediaGuidePlaying.mark($0, at: indexPath, self) }
    }

    @objc(collectionView:willDisplaySupplementaryView:forElementKind:atIndexPath:)
    func collectionView(_ grid: UICollectionView, willDisplaySupplementaryView view: UICollectionReusableView,
                        forElementKind elementKind: String, at indexPath: IndexPath) {
        (view as? ChannelColumnView).map { RemediaGuidePlaying.mark($0, at: indexPath, self) }
    }
}
