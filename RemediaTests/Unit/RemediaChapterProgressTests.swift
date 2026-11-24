// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaChapterProgressTests.swift
//  Remedia
//
//  Where a title is playing, on the chapters of the player's info pane. The row of chapter
//  cards said "Watching" on the chapter that played as the pane opened, and nothing said how far through
//  it the title was, or which chapter played after a seek or a chapter's end. Now the card of the chapter
//  that plays wears a thin line along the foot of its picture, filled as far as that chapter has played.
//  It goes by the playhead alone, it is left out where no part can be worked out, and it follows the
//  playhead only while its row is on screen. And the word "Watching" goes with the chapter that plays, as
//  the line does, with the row's current card: the two tests of the word.
//
//  The first three tests are of the rule. The others draw a row of chapter cards as the player makes one,
//  with a clock of the test's own for the playhead and the title's length, in a window of the test's own
//  so that it animates. The last plays the 40-second fixture in the app's own player, with no server.
//  Waits are by the clock.
//

import Combine
import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaChapterProgressTests: XCTestCase {

    private var reduced: (() -> Bool)!

    override func setUp() async throws {
        reduced = RemediaMotion.isReduced
        RemediaMotion.isReduced = { false }
    }

    override func tearDown() async throws {
        RemediaMotion.isReduced = reduced
    }

    // MARK: - A film

    /// A film's length here, in seconds.
    private let length: TimeInterval = 6000

    private func chapter(_ index: Int, from start: Int, to end: Int?) -> TitleChapter {
        TitleChapter(id: nil, tag: "Part \(index)", index: index, startTimeOffset: start * 1000,
                     endTimeOffset: end.map { $0 * 1000 }, thumb: nil)
    }

    /// A film in four chapters as a Jellyfin server sends them: each ends where the next one starts, and
    /// the last has no end of its own.
    private var film: [TitleChapter] {
        [chapter(1, from: 0, to: 1500), chapter(2, from: 1500, to: 3500), chapter(3, from: 3500, to: 4500),
         chapter(4, from: 4500, to: nil)]
    }

    /// The rule, for the film unless another is named, and for its length unless another is named.
    private func playing(at time: TimeInterval, in chapters: [TitleChapter]? = nil,
                         of length: TimeInterval? = nil) -> (index: Int, part: Double?)? {
        RemediaChapterProgress.playing(at: time, in: chapters ?? film, of: length ?? self.length)
    }

    // MARK: - The rule

    func test_theChapterThatHoldsTheTime_isTheOneThatPlays_andItsPartIsWhatHasPlayedOfIt() throws {
        let asked: [(time: TimeInterval, index: Int, part: Double)] = [
            (0, 0, 0), (750, 0, 0.5), (1499, 0, 1499.0 / 1500),
            (1500, 1, 0),   // a chapter's end is the next chapter's start
            (2500, 1, 0.5), (3500, 2, 0), (4250, 2, 0.75),
        ]
        for expected in asked {
            let found = try XCTUnwrap(playing(at: expected.time), "no chapter plays at \(expected.time) s")
            XCTAssertEqual(found.index, expected.index, "the chapter that plays at \(expected.time) s")
            XCTAssertEqual(try XCTUnwrap(found.part, "no part at \(expected.time) s"), expected.part, accuracy: 0.0001,
                           "how much of its chapter has played at \(expected.time) s")
        }
    }

    /// The title's length is the end of its last chapter, where the length is known.
    func test_theLastChapter_endsWhereTheTitleDoes() throws {
        XCTAssertEqual(playing(at: 5250)?.index, 3)
        XCTAssertEqual(try XCTUnwrap(playing(at: 5250)?.part), 0.5, accuracy: 0.0001,
                       "750 of the 1,500 seconds between the last chapter's start and the title's end")
        XCTAssertEqual(try XCTUnwrap(playing(at: 4500)?.part), 0, accuracy: 0.0001)

        // The title's last instant, and a playhead a little past it, are its last chapter's, played whole.
        XCTAssertEqual(playing(at: 6000)?.index, 3)
        XCTAssertEqual(try XCTUnwrap(playing(at: 6000)?.part), 1, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(playing(at: 6002)?.part), 1, accuracy: 0.0001)

        // A last chapter that says where it ends is measured to there, and holds nothing after it.
        let endsEarly = [chapter(1, from: 0, to: 3000), chapter(2, from: 3000, to: 5000)]
        XCTAssertEqual(try XCTUnwrap(playing(at: 4000, in: endsEarly)?.part), 0.5, accuracy: 0.0001)
        XCTAssertNil(playing(at: 5500, in: endsEarly), "a chapter that ended before the title did still plays after its end")
    }

    /// Where a chapter's times cannot say how much of it has played, no part is given.
    func test_whereNoPartCanBeWorkedOut_thereIsNone() throws {
        XCTAssertEqual(try XCTUnwrap(playing(at: 5000)?.part, "premise: with the title's length known, its last chapter has a part"),
                       1.0 / 3, accuracy: 0.0001)

        // No next start and no length: the last chapter still plays, and how far through it cannot be told.
        for unknown in [0, -1, TimeInterval.nan, TimeInterval.infinity] {
            XCTAssertEqual(playing(at: 5000, of: unknown)?.index, 3, "the last chapter plays, whatever the title's length (\(unknown))")
            XCTAssertNil(playing(at: 5000, of: unknown)?.part, "a part of a chapter with no end, in a title of length \(unknown)")
        }
        // A chapter of a film that is one chapter long, with no length to measure it against.
        XCTAssertNil(playing(at: 10, in: [chapter(1, from: 0, to: nil)], of: 0)?.part)

        // A chapter of no length holds no time.
        XCTAssertNil(playing(at: 0, in: [chapter(1, from: 0, to: 0)]), "a chapter of no length plays")
        let withAnEmptyOne = [chapter(1, from: 0, to: 1500), chapter(2, from: 1500, to: 1500), chapter(3, from: 1500, to: nil)]
        XCTAssertEqual(playing(at: 1500, in: withAnEmptyOne)?.index, 2, "the chapter after one of no length")

        // And a time no chapter holds is no chapter's: before the first one, or no time at all.
        XCTAssertNil(playing(at: 30, in: [chapter(1, from: 60, to: nil)]))
        XCTAssertNil(playing(at: .nan))
        XCTAssertNil(playing(at: 100, in: []))
        // A chapter with no start is passed over.
        let noStart = TitleChapter(id: nil, tag: nil, index: 1, startTimeOffset: nil, endTimeOffset: 1_500_000, thumb: nil)
        XCTAssertNil(playing(at: 100, in: [noStart]))
    }

    // MARK: - A row of chapter cards

    private typealias Clock = CurrentValueSubject<(TimeInterval, TimeInterval), Never>

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        var found: [T] = []
        for view in root.subviews {
            if let view = view as? T { found.append(view) }
            found += views(type, in: view)
        }
        return found
    }

    /// A wait by the clock until `arrived`, three seconds at most.
    private func eventually(within seconds: TimeInterval = 3, _ arrived: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    /// Half a second in which nothing is waited for: what is asserted after it did not happen.
    private func aWhile() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    }

    /// A row of chapter cards as the player makes one for `chapters`, following `clock`: the playhead and the
    /// title's length. The card at `watching` is marked as the pane marks the chapter that plays as it opens.
    /// In no window.
    private func row(of chapters: [TitleChapter], following clock: AnyPublisher<(TimeInterval, TimeInterval), Never>,
                     watching: Int? = nil) -> PlayerCardRowView {
        let cards = chapters.enumerated().map { index, chapter in
            PlayerCardRowView.Card(imageURL: nil, eyebrow: index == watching ? String(localized: "Watching") : nil,
                                   title: chapter.tag ?? "", isCurrent: index == watching, onSelect: {})
        }
        let row = PlayerCardRowView(cards: cards)
        row.frame = CGRect(x: 80, y: 700, width: 1760, height: PlayerCardRowView.cardSize.height)
        RemediaChapterLine.follow(clock, through: chapters, on: row)
        return row
    }

    /// Puts a row on screen, in a window of the test's own on the app's scene (UIKit attaches no animation
    /// to a view whose window is on no screen), and waits until the screen has shown it.
    @discardableResult
    private func onScreen(_ row: UIView) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.addSubview(row)
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        eventually { window.layer.presentation() != nil }
        XCTAssertNotNil(window.layer.presentation(), "premise: the screen has shown the row's window")
        row.layoutIfNeeded()
        return window
    }

    /// The cards of a row, by where they stand in it, from its start.
    private func cards(of row: UIView) -> [UIControl] {
        row.layoutIfNeeded()
        return views(UIControl.self, in: row).sorted { $0.convert($0.bounds, to: row).minX < $1.convert($1.bounds, to: row).minX }
    }

    /// The row's line. A row has one, whichever card wears it.
    private func line(of row: UIView) throws -> RemediaChapterLine {
        let lines = views(RemediaChapterLine.self, in: row)
        XCTAssertLessThanOrEqual(lines.count, 1, "a row has more than one line")
        return try XCTUnwrap(lines.first, "the row has no line")
    }

    /// The place among `cards` of the one that wears `line`, when the line shows.
    private func card(wearing line: RemediaChapterLine, among cards: [UIControl]) -> Int? {
        line.isHidden ? nil : cards.firstIndex { line.isDescendant(of: $0) }
    }

    /// Whether the line, or its fill, is on its way somewhere.
    private func isMoving(_ line: RemediaChapterLine) -> Bool {
        ([line as UIView] + line.subviews).contains { !($0.layer.animationKeys() ?? []).isEmpty }
    }

    // MARK: - The line

    /// A thin line runs along the foot of the playing chapter's picture, filled as far as that chapter
    /// has played.
    func test_theCardOfTheChapterThatPlays_wearsAThinLineAlongItsFoot_filledAsFarAsTheChapterHasPlayed() throws {
        let clock = Clock((2500, length))   // half way through the second chapter
        let row = self.row(of: film, following: clock.eraseToAnyPublisher(), watching: 1)
        try onScreen(row)
        let cards = self.cards(of: row)
        XCTAssertEqual(cards.count, 4, "premise: a card for each chapter")
        XCTAssertEqual(cards.map(\.bounds.size), Array(repeating: PlayerCardRowView.cardSize, count: 4), "premise: at a card's own size")
        let line = try self.line(of: row)

        eventually { self.card(wearing: line, among: cards) == 1 && line.fillWidth.constant == 160 }

        XCTAssertEqual(card(wearing: line, among: cards), 1, "the line is not on the card of the chapter that plays")
        row.layoutIfNeeded()
        let size = PlayerCardRowView.cardSize
        XCTAssertEqual(line.convert(line.bounds, to: cards[1]),
                       CGRect(x: 0, y: size.height - RemediaChapterLine.height, width: size.width, height: RemediaChapterLine.height),
                       "the line does not run along the foot of the card")
        XCTAssertLessThanOrEqual(RemediaChapterLine.height, 4, "a thin line")
        XCTAssertEqual(line.fillWidth.constant, 160, "half of the card's 320 pt, for half of the chapter")
        let fill = try XCTUnwrap(line.subviews.first, "the line has no fill")
        XCTAssertEqual(fill.frame, CGRect(x: 0, y: 0, width: 160, height: RemediaChapterLine.height),
                       "the fill does not start where the line does, as thick as the line")

        // It lies in the card's picture, which cuts it to the card's rounded corners, over everything else there.
        let picture = try XCTUnwrap(line.superview)
        XCTAssertTrue(picture.clipsToBounds, "nothing cuts the line's ends to the card's corners")
        XCTAssertEqual(picture.convert(picture.bounds, to: cards[1]), cards[1].bounds, "the line is not in the card's picture")
        XCTAssertTrue(picture.subviews.last === line, "something of the card lies over its line")
        XCTAssertFalse(line.isUserInteractionEnabled, "the line takes presses meant for its card")
    }

    /// A seek, or a chapter's end, moves the line to the chapter that plays then. And the
    /// line goes by the playhead alone: the card that was marked as the pane opened does not hold it.
    func test_aChaptersEnd_orASeek_movesTheLineToTheChapterThatPlaysThen() throws {
        let clock = Clock((1499, length))   // the last second of the first chapter
        let row = self.row(of: film, following: clock.eraseToAnyPublisher(), watching: 0)
        try onScreen(row)
        let cards = self.cards(of: row), line = try self.line(of: row)
        eventually { self.card(wearing: line, among: cards) == 0 }
        XCTAssertEqual(card(wearing: line, among: cards), 0, "premise: the first chapter plays, and its card has the line")

        clock.send((1500, length))          // the first chapter's end is the second one's start
        eventually { self.card(wearing: line, among: cards) == 1 }
        XCTAssertEqual(card(wearing: line, among: cards), 1, "the line stayed on a chapter that is over")
        XCTAssertEqual(line.fillWidth.constant, 0, "a chapter that has just begun has played none of itself")
        XCTAssertEqual(views(RemediaChapterLine.self, in: row).count, 1, "the card of the chapter before kept a line")

        clock.send((5250, length))          // a seek far on, into the last chapter
        eventually { self.card(wearing: line, among: cards) == 3 && line.fillWidth.constant == 160 }
        XCTAssertEqual(card(wearing: line, among: cards), 3, "a seek on did not move the line")
        XCTAssertEqual(line.fillWidth.constant, 160, "the last chapter ends where the title does: half of it has played")

        clock.send((750, length))           // and a seek back
        eventually { self.card(wearing: line, among: cards) == 0 && line.fillWidth.constant == 160 }
        XCTAssertEqual(card(wearing: line, among: cards), 0, "a seek back did not move the line")
        XCTAssertEqual(line.fillWidth.constant, 160)

        clock.send((1125, length))          // the playhead moves on in the chapter
        eventually { line.fillWidth.constant == 240 }
        XCTAssertEqual(line.fillWidth.constant, 240, "three quarters of the first chapter")
        XCTAssertEqual(card(wearing: line, among: cards), 0)
        row.layoutIfNeeded()
        XCTAssertEqual(line.convert(line.bounds, to: cards[0]).maxY, PlayerCardRowView.cardSize.height, accuracy: 0.01,
                       "back on the first card, the line is not along its foot")
    }

    /// Where a chapter's times cannot say how much of it has played, the line is left out.
    func test_whereNoPartCanBeWorkedOut_theLineIsLeftOut_andItComesOnceThereIsOne() throws {
        let clock = Clock((5250, 0))        // in the last chapter, which has no end, of a title whose length is not known
        let row = self.row(of: film, following: clock.eraseToAnyPublisher(), watching: 3)
        try onScreen(row)
        let cards = self.cards(of: row)

        aWhile()
        XCTAssertTrue(views(RemediaChapterLine.self, in: row).allSatisfy(\.isHidden),
                      "a line shows for a chapter with no end, in a title whose length is not known")

        clock.send((5250, length))          // the title's length arrives
        let line = try self.line(of: row)
        eventually { self.card(wearing: line, among: cards) == 3 && line.fillWidth.constant == 160 }
        XCTAssertEqual(card(wearing: line, among: cards), 3, "the line did not come once the title's length was known")
        XCTAssertEqual(line.fillWidth.constant, 160)

        clock.send((.nan, length))          // a playhead no chapter holds
        eventually { line.isHidden }
        XCTAssertTrue(line.isHidden, "the line stayed with no chapter playing")

        clock.send((2500, length))
        eventually { self.card(wearing: line, among: cards) == 1 && line.fillWidth.constant == 160 }
        XCTAssertEqual(card(wearing: line, among: cards), 1, "and it did not come back with a chapter that plays")
        XCTAssertEqual(line.fillWidth.constant, 160)
    }

    /// The line follows the playhead only while its row is on screen: a pane that is closed, or shows another
    /// tab, costs nothing.
    func test_aRowThatIsNotOnScreen_followsNothing() throws {
        var subscribed = 0, cancelled = 0
        let clock = Clock((2500, length))
        let counted = clock.handleEvents(receiveSubscription: { _ in subscribed += 1 }, receiveCancel: { cancelled += 1 })
            .eraseToAnyPublisher()
        let row = self.row(of: film, following: counted, watching: 1)
        row.layoutIfNeeded()
        aWhile()
        XCTAssertEqual(subscribed, 0, "a row in no window follows the playhead")

        let window = try onScreen(row)
        let cards = self.cards(of: row), line = try self.line(of: row)
        eventually { self.card(wearing: line, among: cards) == 1 }
        XCTAssertEqual(card(wearing: line, among: cards), 1, "premise: on screen, the row has its line")
        XCTAssertEqual(subscribed, 1, "premise: on screen, the row follows the playhead")
        XCTAssertEqual(cancelled, 0)

        row.removeFromSuperview()           // the pane is closed, or shows another tab
        XCTAssertEqual(cancelled, 1, "a row taken off the screen still follows the playhead")
        clock.send((5250, length))
        aWhile()
        XCTAssertEqual(card(wearing: line, among: cards), 1, "and its line went on moving")
        XCTAssertEqual(subscribed, 1)

        window.addSubview(row)              // back on screen, it follows again, from where the title is by then
        eventually { self.card(wearing: line, among: cards) == 3 }
        XCTAssertEqual(card(wearing: line, among: cards), 3, "a row back on screen does not show where the title is")
        XCTAssertEqual(subscribed, 2)
    }

    // MARK: - Motion

    /// The line moves as every progress bar does: its first value fills in, a new value on the same bar glides
    /// there, and a bar handed on is simply there. A line that has moved to another chapter is a bar handed on.
    func test_theLinesFirstValueFillsIn_itsNextGlides_andALineOnAnotherChapterIsSimplyThere() throws {
        let clock = Clock((2500, length))
        let row = self.row(of: film, following: clock.eraseToAnyPublisher(), watching: 1)
        try onScreen(row)
        let cards = self.cards(of: row), line = try self.line(of: row)

        eventually { !line.isHidden && line.fillWidth.constant == 160 }
        XCTAssertEqual(line.fillWidth.constant, 160, "premise: the line has its first value")
        XCTAssertTrue(isMoving(line), "a new line's first value does not fill in")

        eventually { !self.isMoving(line) }
        clock.send((2700, length))          // the playhead moves on in the chapter
        eventually { line.fillWidth.constant == 192 }
        XCTAssertEqual(line.fillWidth.constant, 192, "premise: six tenths of the chapter")
        XCTAssertTrue(isMoving(line), "a new value on the same line does not glide there")

        eventually { !self.isMoving(line) }
        XCTAssertFalse(isMoving(line), "premise: the line is at rest")
        clock.send((4000, length))          // a seek into the next chapter
        eventually { self.card(wearing: line, among: cards) == 2 }
        XCTAssertEqual(card(wearing: line, among: cards), 2, "premise: the line is on the next chapter")
        XCTAssertEqual(line.fillWidth.constant, 160, "half of the third chapter")
        XCTAssertFalse(isMoving(line), "a line that has moved to another chapter is not simply there")
    }

    /// With Reduce Motion there is no motion: each value is simply there.
    func test_withReduceMotion_theLineIsSimplyThere() throws {
        RemediaMotion.isReduced = { true }
        let clock = Clock((2500, length))
        let row = self.row(of: film, following: clock.eraseToAnyPublisher(), watching: 1)
        try onScreen(row)
        let line = try self.line(of: row)

        eventually { !line.isHidden && line.fillWidth.constant == 160 }
        XCTAssertEqual(line.fillWidth.constant, 160)
        XCTAssertFalse(isMoving(line), "the first value moves in")
        clock.send((2700, length))
        eventually { line.fillWidth.constant == 192 }
        XCTAssertEqual(line.fillWidth.constant, 192)
        XCTAssertFalse(isMoving(line), "a new value glides")
    }

    // MARK: - Bright pictures and dark ones

    /// sRGB's curve: the luminance of a grey, 0 for black to 1 for white.
    private func luminance(ofGrey grey: Double) -> Double {
        grey <= 0.04045 ? grey / 12.92 : pow((grey + 0.055) / 1.055, 2.4)
    }

    /// How far two greys stand apart: 1 to 1 for the same grey, 21 to 1 for white on black.
    private func contrast(_ one: Double, _ other: Double) -> Double {
        let (light, dark) = (max(luminance(ofGrey: one), luminance(ofGrey: other)), min(luminance(ofGrey: one), luminance(ofGrey: other)))
        return (light + 0.05) / (dark + 0.05)
    }

    /// The grey that shows where `colour`, a grey with some alpha, lies over `ground`.
    private func grey(of colour: UIColor, over ground: Double) throws -> Double {
        var white: CGFloat = 0, alpha: CGFloat = 0
        XCTAssertTrue(colour.getWhite(&white, alpha: &alpha), "premise: the line's colours are greys")
        return Double(white * alpha) + (1 - Double(alpha)) * ground
    }

    /// The line reads on a bright picture and on a dark one. It lies over the dark
    /// band a card's title is read on, which is as dark as it gets at the card's foot. Worked out from the
    /// line's own colours and the card's own band: the part played stands out from the rest of the line on a
    /// white picture and on a black one, and the line itself shows on both, since a chapter that has just
    /// begun has no part played to show.
    func test_theLine_readsOnABrightPictureAndOnADarkOne() throws {
        let clock = Clock((2500, length))
        let row = self.row(of: film, following: clock.eraseToAnyPublisher(), watching: 1)
        try onScreen(row)
        let cards = self.cards(of: row), line = try self.line(of: row)
        eventually { self.card(wearing: line, among: cards) == 1 }
        XCTAssertEqual(card(wearing: line, among: cards), 1, "premise: the line is on its card")
        row.layoutIfNeeded()

        let picture = try XCTUnwrap(line.superview)
        let band = try XCTUnwrap(picture.subviews.first { $0.layer is CAGradientLayer }, "premise: the band a card's title is read on")
        let bandAt = try XCTUnwrap(picture.subviews.firstIndex(of: band)), lineAt = try XCTUnwrap(picture.subviews.firstIndex(of: line))
        XCTAssertLessThan(bandAt, lineAt, "the band lies over the line")
        XCTAssertEqual(band.frame.maxY, picture.bounds.maxY, accuracy: 0.01, "premise: the band reaches the card's foot")
        XCTAssertEqual(band.frame.width, picture.bounds.width, accuracy: 0.01, "premise: and is as wide as the card")
        let foot = try XCTUnwrap(((band.layer as? CAGradientLayer)?.colors as? [CGColor])?.last?.alpha, "premise: the band's black at its foot")
        XCTAssertGreaterThan(foot, 0.5, "premise: the band is dark at the card's foot")

        // The line's card says "Watching", and its band is the taller one. The other cards' band is lower, and
        // so a little less dark where a line lies: the line is worked out on that one too.
        let heights = Set(bands(of: cards))
        XCTAssertEqual(heights, [82, 108], "premise: a card's band has one of two heights")
        XCTAssertEqual(band.bounds.height, 108, "premise: the line's card has the taller band")
        for height in heights.sorted() {
            // The band is at its least dark, under the line, at the line's upper edge.
            let black = Double(foot) * Double((height - RemediaChapterLine.height) / height)
            for (name, shade) in [("white", 1.0), ("mid grey", 0.5), ("black", 0.0)] {
                let ground = shade * (1 - black)
                let track = try grey(of: RemediaChapterLine.track, over: ground)
                let played = try grey(of: RemediaChapterLine.played, over: track)
                let which = "on a \(name) picture, with a band \(Int(height)) pt high"
                XCTAssertGreaterThanOrEqual(contrast(played, track), 3,
                                            "the part played stands \(contrast(played, track)) to 1 from the rest of the line \(which)")
                XCTAssertGreaterThanOrEqual(contrast(track, ground), 1.5,
                                            "the line stands \(contrast(track, ground)) to 1 from its picture \(which)")
                XCTAssertGreaterThan(played, track, "the part played is the lighter one \(which)")
            }
        }
    }

    // MARK: - The word "Watching"

    /// What each card says over its title, by where the cards stand: nil for a card that says nothing there.
    /// A card writes it 160 pt down its picture, right over its title.
    private func words(on cards: [UIControl]) -> [String?] {
        cards.map { card in
            card.layoutIfNeeded()
            let over = views(UILabel.self, in: card).first { abs($0.convert($0.bounds, to: card).minY - 160) < 0.5 }
            return over.flatMap { $0.isHidden ? nil : $0.text }
        }
    }

    /// How high the dark band is that each card's words are read on: 108 pt under a card that says something
    /// over its title, 82 pt under one that does not.
    private func bands(of cards: [UIControl]) -> [CGFloat] {
        cards.map { card in
            card.layoutIfNeeded()
            return views(UIView.self, in: card).first { $0.layer is CAGradientLayer }?.bounds.height ?? 0
        }
    }

    /// The pane writes "Watching" on the card of the chapter that plays as it opens,
    /// and the word stayed there: with the row open across a chapter's end, the word stood on one card and the
    /// line on the next. Now the word goes with the chapter that plays, as the line does.
    func test_theWordWatching_goesWithTheChapterThatPlays_asTheLineDoes() throws {
        let watching = String(localized: "Watching")
        let clock = Clock((1499, length))   // the last second of the first chapter
        let row = self.row(of: film, following: clock.eraseToAnyPublisher(), watching: 0)
        try onScreen(row)
        let cards = self.cards(of: row), line = try self.line(of: row)
        eventually { self.card(wearing: line, among: cards) == 0 }
        var said: [String?] = [watching, nil, nil, nil]
        XCTAssertEqual(words(on: cards), said, "premise: the card of the chapter that played as the pane opened says so")
        XCTAssertEqual(bands(of: cards), [108, 82, 82, 82], "premise: and its band is the taller one, which the word is read on")

        clock.send((1500, length))          // the first chapter's end is the second one's start
        said = [nil, watching, nil, nil]
        eventually { self.words(on: cards) == said }
        XCTAssertEqual(words(on: cards), said, "the word stayed on a chapter that is over")
        XCTAssertEqual(bands(of: cards), [82, 108, 82, 82], "the taller band did not go with the word")
        XCTAssertEqual(card(wearing: line, among: cards), 1, "premise: the line is on the card that says so")

        // The word needs no part: the last chapter of a title whose length is not known plays, and its card
        // says so, with no line.
        clock.send((5250, 0))
        said = [nil, nil, nil, watching]
        eventually { self.words(on: cards) == said }
        XCTAssertEqual(words(on: cards), said, "a chapter that plays, with no part to show, does not say so")
        XCTAssertTrue(line.isHidden, "premise: there is no line where no part can be worked out")

        // And with a playhead no chapter holds, no card says it.
        clock.send((.nan, length))
        said = [nil, nil, nil, nil]
        eventually { self.words(on: cards) == said }
        XCTAssertEqual(words(on: cards), said, "a card says so with no chapter playing")
        XCTAssertEqual(bands(of: cards), [82, 82, 82, 82], "a taller band is left with no word on it")
    }

    /// Down from the pills lands on the row's current card, "as AVKit's chapters do": the card that says
    /// "Watching", which is then the chapter that plays now.
    func test_focusThatComesDownToTheRow_landsOnTheChapterThatPlaysNow() throws {
        let clock = Clock((750, length))
        let row = self.row(of: film, following: clock.eraseToAnyPublisher(), watching: 0)
        try onScreen(row)
        let cards = self.cards(of: row), line = try self.line(of: row)
        eventually { self.card(wearing: line, among: cards) == 0 }
        XCTAssertTrue(row.preferredFocusEnvironments.first === cards[0],
                      "premise: the row prefers the card of the chapter that played as the pane opened")

        clock.send((4000, length))          // the third chapter plays by now
        eventually { row.preferredFocusEnvironments.first === cards[2] }
        XCTAssertTrue(row.preferredFocusEnvironments.first === cards[2],
                      "focus that comes down from the pills lands on a chapter that is over")
    }

    // MARK: - In the player

    private typealias Started = (window: UIWindow, page: PlayerContainerViewController, player: UniversalPlayerViewModel,
                                 rail: PlayerRailView)

    /// Waits until `arrived`, `seconds` at most, and keeps `window` key meanwhile: the app's own window takes
    /// key back now and then.
    private func eventually(in window: UIWindow, within seconds: TimeInterval = 3, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end {
            if !window.isKeyWindow { window.makeKey() }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// The app's own player, on screen and playing the 40-second fixture as a Jellyfin title in three chapters:
    /// 0 to 20 seconds, 20 to 25, and from 25 on, with no end of its own, as a server sends a last chapter.
    private func startedTitle() async throws -> Started {
        let bundle = Bundle(for: Self.self)
        let clip = try XCTUnwrap(bundle.url(forResource: "muted-subtitles", withExtension: "mkv")
            ?? bundle.url(forResource: "muted-subtitles", withExtension: "mkv", subdirectory: "Fixtures"))
        let movie = JellyfinFixtures.mediaItem("movie")
        let file = MediaSource(id: "a", container: "mkv", duration: 40, bitrate: nil, fileSize: nil, fileName: nil,
                               versionName: nil, videoResolution: "sd", videoTracks: [], audioTracks: [],
                               subtitleTracks: [], streamKind: .directPlay, streamURL: clip)
        let chapters = [MediaChapter(id: "0", title: "One", start: 0, end: 20, thumbnailURL: nil),
                        MediaChapter(id: "1", title: "Two", start: 20, end: 25, thumbnailURL: nil),
                        MediaChapter(id: "2", title: "Three", start: 25, end: nil, thumbnailURL: nil)]
        let detail = MediaItemDetail(item: movie, tagline: nil, genres: [], studios: [], cast: [], directors: [],
                                     writers: [], chapters: chapters, mediaSources: [file], trailerURL: nil,
                                     contentRating: nil, nextEpisode: nil, collections: [])
        let playback = ProviderPlayback(
            provider: StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin), item: movie, detail: detail,
            stream: StreamInfo(source: file, playSessionID: "session", trackInfoAvailable: true),
            extras: PlaybackExtras(markers: []))
        let player = UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = AppearingHost()
        window.rootViewController = host
        window.makeKeyAndVisible()
        let page = try XCTUnwrap(PlayerPresenter.makeViewController(viewModel: player) as? PlayerContainerViewController)
        addTeardownBlock { @MainActor in
            player.stopPlayback()
            host.dismiss(animated: false)
            window.isHidden = true
            appWindow?.makeKey()
        }
        await eventually(in: window) { host.appeared }
        XCTAssertTrue(host.appeared, "premise: the page under the player is on screen")
        host.present(page, animated: false)
        // The first title a whole run starts can wait over a minute for the simulator's own system app before the
        // engine goes on, so the wait is long. It ends as soon as the title plays.
        await eventually(in: window, within: 90) { player.playbackState == .playing }
        XCTAssertEqual(player.playbackState, .playing, "the title did not start")
        let rail = try XCTUnwrap(views(PlayerRailView.self, in: page.view).first, "the player's controls")
        return (window, page, player, rail)
    }

    /// The whole of it in the app's own player, on a real file in the engine: the Chapters pill opens the row,
    /// the card of the chapter that plays has the line, filled as far as the player's own clock says, and a
    /// seek into the last chapter, which ends where the title does, moves it there.
    func test_inThePlayer_theChaptersShowWhereTheTitlePlays_andASeekMovesTheLine() async throws {
        let title = try await startedTitle()
        title.player.showControlsTemporarily()
        await eventually(in: title.window) { title.rail.alpha > 0.5 }
        XCTAssertGreaterThan(title.rail.alpha, 0.5, "premise: the player's controls are up")

        title.rail.onChapters?()            // Select on the Chapters pill
        await eventually(in: title.window) { !self.views(PlayerCardRowView.self, in: title.page.view).isEmpty }
        let row = try XCTUnwrap(views(PlayerCardRowView.self, in: title.page.view).first, "the chapters did not open")
        let cards = self.cards(of: row)
        XCTAssertEqual(cards.count, 3, "premise: a card for each chapter")

        await eventually(in: title.window) {
            self.views(RemediaChapterLine.self, in: row).first.map { self.card(wearing: $0, among: cards) == 0 && $0.fillWidth.constant > 0 } == true
        }
        let line = try self.line(of: row)
        XCTAssertEqual(card(wearing: line, among: cards), 0, "the first chapter plays, and its card has no line")
        let now = title.player.currentTime
        XCTAssertGreaterThan(now, 0, "premise: the title plays")
        XCTAssertLessThan(now, 15, "premise: in its first chapter")
        XCTAssertEqual(line.fillWidth.constant, CGFloat(320 * now / 20), accuracy: 16,
                       "the line is not filled as far as the first chapter, 20 seconds long, has played at \(now) s")
        let watching = String(localized: "Watching")
        XCTAssertEqual(words(on: cards), [watching, nil, nil], "premise: the pane says so on the chapter that plays as it opens")

        await title.player.seek(to: 30, exact: true)
        await eventually(in: title.window) { self.card(wearing: line, among: cards) == 2 }
        XCTAssertEqual(card(wearing: line, among: cards), 2, "a seek into the last chapter did not move the line there")
        XCTAssertEqual(words(on: cards), [nil, nil, watching], "the pane's word did not go with the line")
        let then = title.player.currentTime
        XCTAssertGreaterThanOrEqual(then, 29.5, "premise: the seek landed")
        // The last chapter has no end of its own: it ends where the title does, at 40 seconds.
        XCTAssertEqual(line.fillWidth.constant, CGFloat(320 * (then - 25) / 15), accuracy: 24,
                       "the line is not filled as far as the last chapter has played at \(then) s")
    }
}

/// A page that says when UIKit has told it that it appeared: a player presented before that is not shown.
private final class AppearingHost: UIViewController {
    private(set) var appeared = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appeared = true
    }
}
