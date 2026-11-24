// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaChapterProgress.swift
//  Remedia
//
//  Where a title is playing, on the chapters of the player's info pane.
//
//  The row of chapter cards says "Watching" on the chapter that played as the pane opened, and focus
//  then moves along the cards. Nothing said how far through that chapter the title was, and after a
//  seek or a chapter's end nothing said which chapter played.
//
//  So the card of the chapter that plays wears a thin line along the foot of its picture, filled as
//  far as that chapter has played. It goes by the playhead and by nothing else: focus on another
//  card leaves it where it is, and a seek or a chapter's end moves it to the chapter that plays then.
//  A chapter ends where the next one starts, and the last one where the title does
//  (`RemediaChapterCaption.holds`, the rule of the scrub's caption). Where no part can be worked out
//  there is no line: a last chapter of a title whose length is not known, a chapter of no length.
//
//  The line is one view for a row (`RemediaChapterLine`), laid in the picture of the card it is on,
//  which cuts its ends to the card's rounded corners. It follows the playhead only while it is in a
//  window: a pane that is closed, or shows another tab, follows nothing.
//
//  Its fill is set through `RemediaMotion.fill`, as every progress bar's is: its first value fills
//  in, the playhead's steps glide, and a line that has moved to another chapter is simply there.
//
//  And the word "Watching" goes with the chapter that plays, as the line does. The pane writes it on
//  the card of the chapter that plays as it opens, and it stayed there: with the row open across a
//  chapter's end, the word stood on one card and the line on the next. The row's current card, where
//  focus that comes down from the pills lands, goes with the word (`PlayerCardRowView.remediaMark`).
//

import Combine
import UIKit

/// Which chapter a title is in, and how far through it.
nonisolated enum RemediaChapterProgress {
    /// The chapter of `chapters` that plays at `time`, by its place in the list, and how much of it has
    /// played, from 0 to 1. `length` is the title's. Both are in seconds; a chapter's own times are in
    /// milliseconds. A chapter ends where the next one starts, and a chapter with no end, the last one,
    /// where the title does. `part` is nil where it cannot be told: the chapter has no end and the
    /// title's length is not known, or the chapter has no length.
    static func playing(at time: TimeInterval, in chapters: [TitleChapter], of length: TimeInterval) -> (index: Int, part: Double?)? {
        for (index, chapter) in chapters.enumerated() {
            guard let from = chapter.startTimeOffset.map({ TimeInterval($0) / 1000 }) else { continue }
            let next = chapter.endTimeOffset.map { TimeInterval($0) / 1000 }
            guard RemediaChapterCaption.holds(time, from: from, to: next ?? .infinity, of: length) else { continue }
            let to = next ?? length
            guard to > from, to.isFinite else { return (index, nil) }
            return (index, min(max((time - from) / (to - from), 0), 1))
        }
        return nil
    }
}

/// The line on the card of the chapter that plays: one for a row of chapter cards. It keeps the row's word
/// for that chapter on the same card.
final class RemediaChapterLine: UIView {
    /// How thick the line is: as the line of how far an episode was watched, on its card.
    static let height: CGFloat = 3
    /// The part of the chapter still to play: a light grey, where an episode card's line has a dark one.
    /// A chapter that has just begun has no part played, so this is then all there is to see of the
    /// line, and a dark grey is lost on a dark picture. Under it is the dark band a card's title is
    /// read on, so on a white picture too it stands back from the white of the part played (a test
    /// works both out from these colours and the card's band).
    static let track = UIColor(white: 0.65, alpha: 0.6)
    /// The part played.
    static let played = UIColor.white
    /// What the card of the chapter that plays says over its title: the pane's own word for it.
    private static let watching = String(localized: "Watching")

    /// The playhead and the title's length, in seconds.
    private let clock: AnyPublisher<(TimeInterval, TimeInterval), Never>
    private let chapters: [TitleChapter]
    /// Held weakly: the line is inside one of the row's cards.
    private weak var row: PlayerCardRowView?
    private let fill = UIView()
    /// How long the fill is. Set through `RemediaMotion.fill`, as every progress bar's is.
    let fillWidth: NSLayoutConstraint
    /// The length the fill was last given, in whole points. The playhead ticks ten times a second, and
    /// a chapter is minutes long: most ticks ask for nothing new.
    private var shownWidth: CGFloat?
    private var following: AnyCancellable?

    /// Puts a line on `row`, a row of one card for each of `chapters` in their order. It follows `clock`,
    /// the playhead and the title's length in seconds, for as long as the row is on screen.
    static func follow(_ clock: AnyPublisher<(TimeInterval, TimeInterval), Never>, through chapters: [TitleChapter],
                       on row: PlayerCardRowView) {
        guard let first = row.remediaPictures.first else { return }
        // In a card from the start, and hidden: from there it hears when the row comes on screen.
        RemediaChapterLine(clock: clock, chapters: chapters, row: row).lay(on: first)
    }

    private init(clock: AnyPublisher<(TimeInterval, TimeInterval), Never>, chapters: [TitleChapter], row: PlayerCardRowView) {
        self.clock = clock
        self.chapters = chapters
        self.row = row
        fillWidth = fill.widthAnchor.constraint(equalToConstant: 0)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isHidden = true
        backgroundColor = Self.track
        fill.backgroundColor = Self.played
        addSubview(fill)
        [self, fill].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            fill.leadingAnchor.constraint(equalTo: leadingAnchor),
            fill.topAnchor.constraint(equalTo: topAnchor),
            fill.bottomAnchor.constraint(equalTo: bottomAnchor),
            fillWidth,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Follows the playhead while the line is in a window, and no longer.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            following = nil
            return
        }
        guard following == nil else { return }
        following = clock.receive(on: DispatchQueue.main).sink { [weak self] time, length in self?.show(at: time, of: length) }
    }

    /// Lays the line along the foot of `picture`, a card's. A line that was on another card leaves it.
    private func lay(on picture: UIView) {
        picture.addSubview(self)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: picture.leadingAnchor),
            trailingAnchor.constraint(equalTo: picture.trailingAnchor),
            bottomAnchor.constraint(equalTo: picture.bottomAnchor),
        ])
    }

    /// The row as it is with the playhead at `time`, in a title `length` long: its line, and the word over the
    /// title of the chapter that plays.
    private func show(at time: TimeInterval, of length: TimeInterval) {
        let playing = RemediaChapterProgress.playing(at: time, in: chapters, of: length)
        // With the line or without it: a chapter can play with no part of it to show.
        row?.remediaMark(current: playing?.index, as: Self.watching)
        guard let pictures = row?.remediaPictures, let playing, let part = playing.part,
              pictures.indices.contains(playing.index) else {
            isHidden = true
            return
        }
        let picture = pictures[playing.index]
        if isHidden || superview !== picture {
            // Another chapter's line now, or a line that was away: simply there, as a bar handed on is.
            RemediaMotion.recycle(fillWidth)
            shownWidth = nil
            if superview !== picture { lay(on: picture) }
            isHidden = false
        }
        let width = (PlayerCardRowView.cardSize.width * CGFloat(part)).rounded()
        guard width != shownWidth else { return }
        shownWidth = width
        RemediaMotion.fill(fillWidth, to: width, in: self)
    }
}
