// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaDetailTransitionTests.swift
//  RemediaTests
//
//  A title's page between its hero and its rows: the motion its slide follows, the blur over its
//  backdrop, the slide itself (when it hands focus over, when it is done, what a turn back or a
//  reset leaves of it), the rows that are drawn lower while it runs, and a season pill in focus.
//  The page-level half, with the remote, is in `RemediaScopeTests`.
//
//  A slide is stepped by hand here (`advanceSlide(at:)`) with times ahead of the clock, so the
//  display link's own steps, which come with earlier times, change nothing. No test asks anything
//  of a server outside the test: a server is `StubMediaProvider`.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaDetailTransitionTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    // MARK: - The motion

    /// Sixty steps a second from `start` on, until the motion says it has arrived: every position on the way.
    private func run(_ motion: inout DetailScrollMotion, from start: CFTimeInterval, frames: Int = 600) -> [Double] {
        var positions: [Double] = []
        for frame in 1...frames {
            let arrived = motion.advance(at: start + Double(frame) / 60)
            positions.append(motion.position)
            if arrived { break }
        }
        return positions
    }

    /// The slide starts gently, only ever goes toward its target, arrives exactly on it, and takes
    /// about a second over a hero's way off the page.
    func test_theMotion_startsGently_neverPassesItsTarget_andArrivesExactly() {
        var motion = DetailScrollMotion(position: 0, target: 1035, time: 100)

        let positions = run(&motion, from: 100)

        XCTAssertLessThanOrEqual(positions[0], 10, "the first step is a small one")
        XCTAssertEqual(positions, positions.sorted(), "it only goes forward")
        XCTAssertEqual(positions.last, 1035, "and ends exactly on its target")
        XCTAssertLessThanOrEqual(positions.max() ?? 0, 1035, "which it never passes")
        XCTAssertGreaterThan(positions.count, 36, "not over in under 0.6 s")
        XCTAssertLessThan(positions.count, 96, "nor still going after 1.6 s")
        XCTAssertEqual(motion.velocity, 0)
    }

    /// Given a new target on its way, the motion goes on from where it is: it slows, turns, and
    /// arrives on the new target, with no jump at the turn.
    func test_theMotion_givenANewTargetOnItsWay_turnsFromWhereItIs() {
        var motion = DetailScrollMotion(position: 0, target: 1035, time: 100)
        for frame in 1...12 { _ = motion.advance(at: 100 + Double(frame) / 60) }
        let turnedAt = motion.position
        let speed = motion.velocity
        XCTAssertGreaterThan(turnedAt, 100)
        XCTAssertGreaterThan(speed, 0)

        motion.target = 0
        let back = run(&motion, from: 100 + 12.0 / 60)

        XCTAssertLessThanOrEqual(abs(back[0] - turnedAt), speed, "the step after the turn is no larger than the one before")
        XCTAssertEqual(back.last, 0)
        XCTAssertGreaterThanOrEqual(back.min() ?? -1, 0, "and it does not pass the place it came from")
    }

    /// A step with a time that is not later, or less than a millisecond later, moves nothing.
    func test_theMotion_doesNothing_withATimeThatIsNotLater() {
        var motion = DetailScrollMotion(position: 0, target: 500, time: 100)

        XCTAssertFalse(motion.advance(at: 100))
        XCTAssertFalse(motion.advance(at: 99))
        XCTAssertFalse(motion.advance(at: 100.0004))

        XCTAssertEqual(motion.position, 0)
    }

    // MARK: - The blur

    /// The blur is hidden while the page is on its hero and is as strong as the page is far into
    /// its rows. The strength is its mask's alpha, never the effect view's own.
    func test_theBlur_isHiddenOnTheHero_andAsStrongAsThePageIsFarIntoItsRows() throws {
        let blur = DetailBackdropBlurView()
        blur.frame = screen
        blur.layoutIfNeeded()
        let effect = try XCTUnwrap(blur.subviews.first as? UIVisualEffectView)
        XCTAssertTrue(blur.isHidden, "as it is made")
        XCTAssertFalse(blur.isUserInteractionEnabled, "it takes no press")

        blur.update(progress: 0.4)
        XCTAssertFalse(blur.isHidden)
        XCTAssertEqual(try XCTUnwrap(effect.mask?.backgroundColor).cgColor.alpha, 0.4, accuracy: 0.001)
        XCTAssertEqual(effect.mask?.frame, effect.bounds)
        XCTAssertEqual(effect.alpha, 1)

        blur.update(progress: 3)
        XCTAssertEqual(try XCTUnwrap(effect.mask?.backgroundColor).cgColor.alpha, 1, accuracy: 0.001, "no stronger than whole")

        blur.update(progress: 0)
        XCTAssertTrue(blur.isHidden)
    }

    // MARK: - The slide

    /// A film's rows on screen once they hold its cast and its information: a film with no trailer,
    /// whose first row is Cast & Crew. The rows view, and the collection that scrolls them.
    private func filmRows() async throws -> (view: BelowFoldCollectionView, rows: UICollectionView) {
        let server = StubMediaProvider(id: "jellyfin:detail-transition-\(UUID().uuidString)", kind: .jellyfin)
        MediaProviderRegistry.shared.register(server)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: server.id) }
        let film = JellyfinFixtures.mediaItem("film", providerID: server.id)
        let people = ["ada", "ben", "cy"].map { MediaPerson(id: $0, name: $0, role: "A part", imageURL: nil) }
        let detail = MediaItemDetail(
            item: film, tagline: nil, genres: ["Drama"], studios: [], cast: people, directors: [], writers: [],
            chapters: [], mediaSources: [], trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [])
        server.detailResult = detail

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = screen
        let host = UIViewController()
        let view = BelowFoldCollectionView(frame: screen)
        host.view = view
        window.rootViewController = host
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }

        view.configure(item: film, detail: detail)
        let rows = try XCTUnwrap(view.subviews.compactMap { $0 as? UICollectionView }.first)
        let source = try XCTUnwrap(rows.dataSource as? UICollectionViewDiffableDataSource<BelowFoldSectionKind, BelowFoldItem>)
        for _ in 0..<150 where !source.snapshot().sectionIdentifiers.contains(.info) { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(source.snapshot().sectionIdentifiers.first, .cast, "the film's first row is its cast")
        view.layoutIfNeeded()
        return (view, rows)
    }

    /// Where the rows rest on the hero, and where focus rests the film's first row.
    private func rests(of rows: UICollectionView) throws -> (hero: CGFloat, details: CGFloat) {
        let first = try XCTUnwrap(rows.layoutAttributesForItem(at: IndexPath(item: 0, section: 0)))
        return (-BelowFoldCollectionView.detailsTopY, first.frame.minY - BelowFoldCollectionView.detailsTopY)
    }

    /// Steps a slide sixty times a second, from a time ahead of the clock, until `stop` says so.
    @discardableResult
    private func step(_ view: BelowFoldCollectionView, from start: CFTimeInterval, frames: ClosedRange<Int> = 1...240,
                      until stop: () -> Bool = { false }) -> Int {
        for frame in frames {
            view.advanceSlide(at: start + Double(frame) / 60)
            if stop() { return frame }
        }
        return frames.upperBound
    }

    /// The slide into the rows says once that the first row can take focus, before it has arrived,
    /// then says once that it is done, on the place focus rests that row.
    func test_aSlideIntoTheRows_handsFocusOverOnceOnItsWay_andIsDoneOnceWhereFocusRestsTheRow() async throws {
        let (view, rows) = try await filmRows()
        let rest = try rests(of: rows)
        XCTAssertGreaterThan(rows.numberOfSections, 0, "premise: the film has rows")
        XCTAssertEqual(rows.contentOffset.y, rest.hero, accuracy: 0.5, "the rows start on the hero's peek")
        var ready: [CGFloat] = [], done: [CGFloat] = []
        let start = CACurrentMediaTime() + 1000

        view.slideToDetailsTop(animated: true, travelDistance: 1035, onReadyForFocus: { ready.append(rows.contentOffset.y) }) {
            done.append(rows.contentOffset.y)
        }
        XCTAssertTrue(ready.isEmpty, "nothing is on screen to focus as the slide begins")
        step(view, from: start, until: { !ready.isEmpty })
        XCTAssertTrue(done.isEmpty, "the slide is still on its way when the row can take focus")
        XCTAssertLessThan(try XCTUnwrap(ready.first), rest.details - 50)
        step(view, from: start + 10)

        XCTAssertEqual(ready.count, 1)
        XCTAssertEqual(done.count, 1)
        XCTAssertEqual(try XCTUnwrap(done.first), rest.details, accuracy: 0.5)
        XCTAssertEqual(rows.contentOffset.y, rest.details, accuracy: 0.5)
    }

    /// A slide that is turned back on its way goes on from where it is, and only the way back is
    /// ever done: the way in neither hands focus over nor finishes.
    func test_aSlideTurnedBackOnItsWay_goesOnFromWhereItIs_andOnlyTheWayBackIsDone() async throws {
        let (view, rows) = try await filmRows()
        let rest = try rests(of: rows)
        var ready = 0, wentIn = 0, cameBack = 0
        let start = CACurrentMediaTime() + 1000

        view.slideToDetailsTop(animated: true, travelDistance: 1035, onReadyForFocus: { ready += 1 }) { wentIn += 1 }
        step(view, from: start, frames: 1...6)
        let turnedAt = rows.contentOffset.y
        XCTAssertGreaterThan(turnedAt, rest.hero + 20, "the slide is under way")
        XCTAssertEqual(ready, 0, "and not yet far enough for focus")
        view.slideToHeroRest(animated: true, travelDistance: 1035) { cameBack += 1 }
        XCTAssertEqual(rows.contentOffset.y, turnedAt, "the turn itself moves nothing")
        step(view, from: start, frames: 7...300)

        XCTAssertEqual(rows.contentOffset.y, rest.hero, accuracy: 0.5)
        XCTAssertEqual([ready, wentIn, cameBack], [0, 0, 1])
    }

    /// A reset ends a slide: the rows are back on the hero's peek, and nothing of the slide happens later.
    func test_aReset_endsASlide_andNothingOfItHappensLater() async throws {
        let (view, rows) = try await filmRows()
        let rest = try rests(of: rows)
        var called = 0
        let start = CACurrentMediaTime() + 1000

        view.slideToDetailsTop(animated: true, onReadyForFocus: { called += 1 }) { called += 1 }
        step(view, from: start, frames: 1...6)
        view.resetScroll()
        step(view, from: start, frames: 7...300)

        XCTAssertEqual(rows.contentOffset.y, rest.hero, accuracy: 0.5)
        XCTAssertEqual(called, 0)
    }

    /// With no motion asked for, the rows are in their place at once, and the caller hears both
    /// things before the call returns: the row can take focus, and the move is done.
    func test_withNoMotion_theRowsAreThereAtOnce() async throws {
        let (view, rows) = try await filmRows()
        let rest = try rests(of: rows)
        var heard: [String] = []

        view.slideToDetailsTop(animated: false, onReadyForFocus: { heard.append("ready") }) { heard.append("done") }

        XCTAssertEqual(heard, ["ready", "done"])
        XCTAssertEqual(rows.contentOffset.y, rest.details, accuracy: 0.5)

        view.slideToHeroRest(animated: false) { heard.append("back") }
        XCTAssertEqual(heard.last, "back")
        XCTAssertEqual(rows.contentOffset.y, rest.hero, accuracy: 0.5)
    }

    // MARK: - The rows under the first

    /// The rows under the first are drawn as much lower as the host says, each with its name, and
    /// the first row and its own name are drawn in their places. A layout pass changes none of it.
    func test_theRowsUnderTheFirst_areDrawnLower_andTheFirstRowIsNot() async throws {
        let (view, rows) = try await filmRows()
        view.slideToDetailsTop(animated: false)
        rows.layoutIfNeeded()
        func shifts() -> (first: Set<CGFloat>, lower: Set<CGFloat>, firstName: CGFloat?) {
            var first: Set<CGFloat> = [], lower: Set<CGFloat> = []
            for cell in rows.visibleCells {
                guard let section = rows.indexPath(for: cell)?.section else { continue }
                if section == 0 { first.insert(cell.transform.ty) } else { lower.insert(cell.transform.ty) }
            }
            let name = rows.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: 0))
            return (first, lower, name?.transform.ty)
        }
        XCTAssertEqual(shifts().lower, [0], "a row under the first is on screen, in its place")

        view.setLowerRowsOffset(120)
        XCTAssertEqual(shifts().first, [0])
        XCTAssertEqual(shifts().lower, [120])
        XCTAssertEqual(shifts().firstName, 0, "the first row's name stays with its row")
        rows.setNeedsLayout()
        rows.layoutIfNeeded()
        XCTAssertEqual(shifts().lower, [120], "after a layout pass too")

        view.setLowerRowsOffset(0)
        XCTAssertEqual(shifts().lower, [0])
    }

    // MARK: - A season pill

    /// A pill in focus grows its capsule by eight points each way and keeps its own frame, so the
    /// row does not move. While one pill has focus, the selected season's own fill gives way.
    func test_aPillInFocus_growsItsCapsuleNotItsFrame_andTheSelectedPillGivesWay() throws {
        let row = UIStackView(frame: CGRect(x: 0, y: 0, width: 800, height: 66))
        row.spacing = 12
        row.distribution = .equalSpacing   // each pill keeps its own width
        let pills = ["Season 1", "Season 2"].map { name -> SeasonPillView in
            let pill = SeasonPillView()
            pill.configure(label: name, isSelected: name == "Season 1")
            row.addArrangedSubview(pill)
            return pill
        }
        row.layoutIfNeeded()
        func capsule(_ pill: SeasonPillView) throws -> UIView { try XCTUnwrap(pill.subviews.first { !($0 is UILabel) }) }
        func fill(_ pill: SeasonPillView) throws -> CGFloat { try capsule(pill).backgroundColor?.cgColor.alpha ?? 0 }
        let frame = pills[1].frame
        XCTAssertGreaterThan(try fill(pills[0]), 0, "the selected season shows a capsule at rest")
        XCTAssertEqual(try fill(pills[1]), 0)

        pills[1].setFocused(true)

        XCTAssertEqual(pills[1].transform, .identity)
        XCTAssertEqual(pills[1].frame, frame)
        XCTAssertEqual(try capsule(pills[1]).frame.width, frame.width + 8, accuracy: 0.01)
        XCTAssertEqual(try capsule(pills[1]).frame.height, frame.height + 8, accuracy: 0.01)
        XCTAssertGreaterThan(try fill(pills[1]), 0.8)
        XCTAssertEqual(try fill(pills[0]), 0, "one capsule in the row while a pill has focus")

        pills[1].setFocused(false)

        XCTAssertEqual(try capsule(pills[1]).frame.size, frame.size)
        XCTAssertGreaterThan(try fill(pills[0]), 0, "the selected season's capsule is back")
        XCTAssertEqual(try fill(pills[1]), 0)
    }
}
