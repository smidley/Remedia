// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaShelfPlaceTests.swift
//  RemediaTests
//
//  Continue Watching keeps the viewer's place when its row is updated after playback. Focus stays
//  with the title it is on, on that title's card wherever the row's order puts it. The cards are given their
//  new titles in place, in one dissolve, so the card in focus is never taken away. A title that left the row
//  hands focus to the card in its place. And an update that lands late follows focus to where the viewer has
//  moved it since.
//

import UIKit
import XCTest
@testable import Remedia

/// Says when the page it is a child of has been told that it appeared: UIKit tells a page's children after
/// the page itself.
private final class ShelfPlaceAppearance: UIViewController {
    private(set) var appeared = false
    override func loadView() {
        view = UIView(frame: .zero)
        view.isHidden = true
        view.isUserInteractionEnabled = false
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appeared = true
    }
}

/// Counts the times focus moved, as each move is made.
@MainActor
private final class ShelfPlaceFocusMoves {
    private(set) var count = 0
    private var hearing: NSObjectProtocol?

    init() {
        hearing = NotificationCenter.default.addObserver(forName: UIFocusSystem.didUpdateNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.count += 1 }
        }
    }

    func stop() {
        if let hearing { NotificationCenter.default.removeObserver(hearing) }
        hearing = nil
    }
}

/// A row as it stands when a test begins to watch it: its cards that are whole on screen, by place. And from
/// then on, where the row's list stood each time it brought a card on screen.
@MainActor
private final class ShelfPlaceRowWatch {
    let cards: [UICollectionViewCell?]
    private(set) var wentTo: [CGFloat] = []

    init(_ row: ShelfRowCell) {
        let list: UICollectionView = row.rowCollectionView
        cards = (0..<list.numberOfItems(inSection: 0)).map { place -> UICollectionViewCell? in
            list.cellForItem(at: IndexPath(item: place, section: 0)).flatMap { list.bounds.contains($0.frame) ? $0 : nil }
        }
        row.onWillDisplayItem = { [weak self, weak list] _ in   // no page of the app sets this for a row of Home's or a library's
            guard let self, let list else { return }
            self.wentTo.append(list.contentOffset.x)
        }
    }
}

@MainActor
final class RemediaShelfPlaceTests: XCTestCase {
    private let server = StubMediaProvider(id: "jellyfin:scope-test", kind: .jellyfin)   // the server `signIn()` stores
    private let names = ["Night Ferry", "The Long Orbit", "Harbour Lights", "Salt and Iron", "Paper Moons",
                         "Northbound", "The Quiet Year", "Glasshouse", "Low Tide", "Meridian"]
    /// Later than every title of the row was watched: when the title a test plays was left.
    private let justNow = Date(timeIntervalSince1970: 1_000_000 + 3600)
    /// From one card of the row to the next.
    private var pitch: CGFloat { ShelfRowCell.TileKind.continueWatching.pitch }

    override func setUp() async throws {
        try await super.setUp()
        let settings = LibrarySettingsManager.shared
        let order = settings.libraryOrder, hidden = settings.hiddenLibraryKeys
        settings.libraryOrder = []
        settings.hiddenLibraryKeys = []
        let reduced = RemediaMotion.isReduced
        let links = DeepLinkHandler.shared, wasReady = links.isShellReady   // reading the servers tells the link handler
        addTeardownBlock { @MainActor [server] in
            MediaProviderRegistry.shared.unregister(providerID: server.id)
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
            ServerDataStore.shared.reload()
            links.isShellReady = wasReady
            RemediaMotion.isReduced = reduced
            settings.libraryOrder = order
            settings.hiddenLibraryKeys = hidden
        }
    }

    // MARK: - The rule

    /// A title is matched by its show's or its film's id, never by its card's place.
    func test_focusStaysWithItsTitle_whereverTheNewOrderPutsIt() {
        let were = ["a", "b", "c", "d", "e", "f"]
        XCTAssertEqual(RemediaShelfPlace.focus(on: 5, of: were, now: ["f", "a", "b", "c", "d", "e"]), 0,
                       "the title that was played is the row's first now, and focus is on it")
        XCTAssertEqual(RemediaShelfPlace.focus(on: 0, of: were, now: were), 0, "a title that kept its place keeps focus there")
        XCTAssertEqual(RemediaShelfPlace.focus(on: 2, of: were, now: ["f", "a", "b", "c", "d", "e"]), 3,
                       "a title the viewer has moved to is one place on, and focus with it")
        XCTAssertEqual(RemediaShelfPlace.focus(on: 1, of: were, now: ["a", "c", "b", "d", "e", "f"]), 2)
    }

    /// With no successor (a finale, or a show that has left the row), focus goes to the nearest card.
    func test_aTitleThatLeftTheRow_handsFocusToTheCardInItsPlace_orTheRowsLast() {
        XCTAssertEqual(RemediaShelfPlace.focus(on: 2, of: ["a", "b", "c", "d"], now: ["a", "b", "d"]), 2, "the card that took its place")
        XCTAssertEqual(RemediaShelfPlace.focus(on: 3, of: ["a", "b", "c", "d"], now: ["a", "b", "c"]), 2, "the row's last card")
        XCTAssertEqual(RemediaShelfPlace.focus(on: 3, of: ["a", "b", "c", "d"], now: ["x"]), 0)
    }

    func test_thereIsNoCardToFocus_inARowLeftEmpty_orFromAPlaceTheRowNeverHad() {
        XCTAssertNil(RemediaShelfPlace.focus(on: 0, of: ["a"], now: [String]()))
        XCTAssertNil(RemediaShelfPlace.focus(on: 4, of: ["a"], now: ["a"]))
        XCTAssertNil(RemediaShelfPlace.focus(on: -1, of: ["a"], now: ["a"]))
    }

    /// A row's cards are told apart as the row lists them (`RemediaContinueWatching.listed`): a show once, so
    /// an episode by its show, and a film by itself. Only a Continue Watching row is told its titles.
    func test_aContinueWatchingRowsTitles_areAnEpisodesShow_andAFilmItself_andNoOtherRowHasAny() {
        let items = [title(0), title(1), title(0, episode: 7, position: 0)]
        let row = HomeSectionData.hub(id: .hub("watching"), title: "Continue Watching", items: items,
                                      isContinueWatching: true, hubKey: nil, hubIdentifier: nil)
        XCTAssertEqual(row.remediaTitles, [AnyHashable(ref("show-0")), AnyHashable(ref("film-1")), AnyHashable(ref("show-0"))],
                       "the next episode of a show is the show's card still")
        let other = HomeSectionData.hub(id: .hub("newest"), title: "Recently Added", items: items,
                                        isContinueWatching: false, hubKey: nil, hubIdentifier: nil)
        XCTAssertNil(other.remediaTitles, "no other row is told its titles")
    }

    // MARK: - On Home

    /// An episode finished from the middle of a scrolled row: the show's next episode is the row's first card
    /// (the row's order: by last watch), focus is on it, the row shows it, and Select plays it.
    func test_anEpisodeFinishedFromTheMiddleOfAScrolledRow_leavesFocusOnItsShowsNextEpisode_andSelectPlaysIt() throws {
        let home = try openedHome()
        try focus(card: 5, of: home)
        XCTAssertEqual(offset(of: home), 2 * pitch, accuracy: 1, "premise: the row is scrolled two cards on, the card in its fourth place")

        // Episode 6 is watched to its end: the server lists the show's episode 7, not started, by the show's last watch.
        var titles = server.continueWatchingItems
        titles[5] = title(5, episode: 7, position: 0, watched: justNow)
        read(titles, of: home)

        XCTAssertEqual(focusedCard(of: home), 0, "focus is on the show's card, which the row's order puts first"
                       + " (offset \(offset(of: home)), cards \(cards(of: home)))")
        let first = words(onCard: 0, of: home)
        XCTAssertTrue(first.contains(names[5]) && first.contains(line(episode: 7, position: 0)), "which is its next episode's: \(first)")
        XCTAssertEqual(offset(of: home), 0, accuracy: 1, "and the row shows it: at its start")
        XCTAssertEqual(cards(of: home), 10)

        let row = try XCTUnwrap(self.row(of: home))
        XCTAssertTrue(row.preferredFocusEnvironments.first === row.rowCollectionView,
                      "and nothing is left asked for: a later way into the row lands where tvOS puts it")
        let focused = try XCTUnwrap(focusedCard(of: home), "a card is in focus")
        row.collectionView(row.rowCollectionView, didSelectItemAt: IndexPath(item: focused, section: 0))   // Select
        XCTAssertTrue(turn { !self.server.playbackCalls.isEmpty && !ProviderPlayer.isStarting }, "Select plays")
        XCTAssertTrue(server.playbackCalls.allSatisfy { $0.contains("show-5-e7") }, "the next episode, at once: \(server.playbackCalls)")
    }

    /// A title left part way keeps its place: its card keeps focus and is the card that was there, given
    /// its new line.
    func test_anEpisodeLeftPartway_keepsFocusOnItsCard_whichIsGivenItsNewLineInPlace() throws {
        let home = try openedHome()
        try focus(card: 0, of: home)
        let card = try XCTUnwrap(self.card(0, of: home))
        let moves = ShelfPlaceFocusMoves()
        defer { moves.stop() }

        var titles = server.continueWatchingItems
        titles[0] = title(0, position: 1800, watched: justNow)
        read(titles) { self.words(onCard: 0, of: home).contains(self.line(episode: 1, position: 1800)) }
        rest()

        XCTAssertEqual(focusedCard(of: home), 0)
        XCTAssertTrue(self.card(0, of: home) === card, "the card is the one that was there")
        XCTAssertEqual(focusedView(of: home)?.isDescendant(of: card), true, "and it has focus")
        XCTAssertEqual(moves.count, 0, "which was never taken from it")
    }

    /// After a finale, or when the show has left the row: the nearest card, which is the one that took its place,
    /// or the row's last.
    func test_aTitleThatLeftTheRow_onHome_handsFocusToTheCardInItsPlace_andTheLastCardsToTheNewLast() throws {
        let home = try openedHome()
        try focus(card: 5, of: home)
        let card = try XCTUnwrap(self.card(5, of: home))

        // A show's last episode is watched to its end: nothing of the show is left to list.
        var titles = server.continueWatchingItems
        titles.remove(at: 5)
        read(titles) { self.cards(of: home) == 9 && self.words(onCard: 5, of: home).contains(self.names[6]) }
        rest()

        XCTAssertEqual(focusedCard(of: home), 5, "the card in its place")
        XCTAssertEqual(focusedView(of: home)?.isDescendant(of: card), true, "which is the card that was there, given the title after it")
        XCTAssertEqual(offset(of: home), 2 * pitch, accuracy: 1, "and the row stands where it stood")

        // The row's last title leaves it.
        try focus(card: 8, of: home)
        titles.removeLast()
        read(titles) { self.cards(of: home) == 8 }
        rest()

        XCTAssertEqual(focusedCard(of: home), 7, "the row's last card")
        XCTAssertTrue(words(onCard: 7, of: home).contains(names[8]), "\(words(onCard: 7, of: home))")
        let row = try XCTUnwrap(self.row(of: home))
        XCTAssertTrue(row.preferredFocusEnvironments.first === row.rowCollectionView, "and nothing is left asked for")
    }

    /// A late update never pulls focus back from where the viewer has since moved it: focus is on the title the
    /// viewer moved to, which the new order puts one place on.
    func test_aLateUpdate_followsTheTitleTheViewerHasMovedTo_andDoesNotPullFocusBack() throws {
        let home = try openedHome()
        try focus(card: 5, of: home)   // back from the player, on the card that was played
        try focus(card: 3, of: home)   // and on to another title, before the server's answer has landed

        var titles = server.continueWatchingItems
        titles[5] = title(5, episode: 7, position: 0, watched: justNow)
        read(titles, of: home)

        XCTAssertEqual(focusedCard(of: home), 4, "the title the viewer moved to is one place on, and focus with it")
        XCTAssertTrue(words(onCard: 4, of: home).contains(names[3]), "\(words(onCard: 4, of: home))")
    }

    /// A row that gains a title gains a card at its end, and focus goes with its title all the same.
    func test_aRowThatGainsATitle_keepsFocusOnTheTitleItWasOn() throws {
        let home = try openedHome(watching: 9)
        try focus(card: 3, of: home)

        // A title started somewhere else is the one watched last: the row's first, and every other one place on.
        read([title(9, watched: justNow)] + server.continueWatchingItems, of: home)

        XCTAssertEqual(cards(of: home), 10, "the row has a card more")
        XCTAssertEqual(focusedCard(of: home), 4, "and focus is on the title it was on, one place on")
        XCTAssertTrue(words(onCard: 4, of: home).contains(names[3]), "\(words(onCard: 4, of: home))")
        XCTAssertTrue(words(onCard: 3, of: home).contains(names[2]), "the card before it is the title before it: \(words(onCard: 3, of: home))")
    }

    /// Focus that has left the row is not the row's to move. (This holds without the change too: it is a guard.)
    func test_aLateUpdate_leavesFocusThatHasLeftTheRow_whereItIs() throws {
        let home = try openedHome()
        try focus(card: 5, of: home)
        let elsewhere = try focusAnotherRow(of: home)

        var titles = server.continueWatchingItems
        titles[5] = title(5, episode: 7, position: 0, watched: justNow)
        read(titles, of: home)

        XCTAssertTrue(focusedView(of: home) === elsewhere, "focus is where the viewer moved it")
    }

    // MARK: - The dissolve

    /// Inside a card the episode's number and picture dissolve to the new ones (`RemediaMotion.swap`).
    func test_theCardsNewEpisode_dissolvesIn_overTheAppsQuickLength() throws {
        RemediaMotion.isReduced = { false }
        let home = try openedHome()
        try focus(card: 0, of: home)
        let list = try XCTUnwrap(row(of: home)?.rowCollectionView)
        XCTAssertTrue(turn { self.dissolves(of: list).isEmpty }, "premise: the row is at rest")
        // How a dissolve of the app's reads on the view it is in: or what follows would say nothing.
        let probe = UIView(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        home.page.view.addSubview(probe)
        RemediaMotion.swap(in: probe) { probe.backgroundColor = .red }
        XCTAssertEqual(dissolves(of: probe), [RemediaMotion.quick], "premise: a dissolve shows on its view, with its length")
        probe.removeFromSuperview()

        var titles = server.continueWatchingItems
        titles[0] = title(0, episode: 2, position: 0, watched: justNow)
        read(titles) { self.words(onCard: 0, of: home).contains(self.line(episode: 2, position: 0)) }

        // Read in the turn the row was given its titles: the dissolve is under way, whatever the clock.
        XCTAssertEqual(dissolves(of: list), [RemediaMotion.quick], "the row's cards dissolve to their new titles, over the app's quick length")
    }

    /// With Reduce Motion the update is made in place, with no dissolve.
    func test_withReduceMotion_theCardIsGivenItsNewEpisodeAtOnce_inPlace() throws {
        RemediaMotion.isReduced = { true }
        let home = try openedHome()
        try focus(card: 0, of: home)
        let list = try XCTUnwrap(row(of: home)?.rowCollectionView)
        let card = try XCTUnwrap(self.card(0, of: home))
        XCTAssertTrue(turn { self.dissolves(of: list).isEmpty }, "premise: the row is at rest")

        var titles = server.continueWatchingItems
        titles[0] = title(0, episode: 2, position: 0, watched: justNow)
        read(titles) { self.words(onCard: 0, of: home).contains(self.line(episode: 2, position: 0)) }

        // Read in the turn the row was given its titles: a dissolve would be under way, whatever the clock.
        XCTAssertEqual(dissolves(of: list), [], "nothing dissolves")
        XCTAssertTrue(self.card(0, of: home) === card, "the card is the one that was there")
        XCTAssertEqual(focusedView(of: home)?.isDescendant(of: card), true, "and it has focus")
    }

    // MARK: - A row's cell that was handed out again

    /// A row's cell is taken for reuse once its row has left the screen, and can be handed back for the same row
    /// with the titles it shows (a library's list scrolled down and back up). Its next titles are given in place
    /// all the same.
    func test_aRowsCellHandedOutAgainForTheSameTitles_keepsItsPlaceWhenItsNextTitlesLand() throws {
        let home = try openedHome()
        let row = try XCTUnwrap(self.row(of: home)), path = try XCTUnwrap(home.list.indexPath(for: row))
        row.prepareForReuse()   // what a cell is told before it is handed out again
        home.page.collectionView(home.list, willDisplay: row, forItemAt: path)   // and it is given the page's titles: the same
        try focus(card: 2, of: home)
        let first = try XCTUnwrap(card(0, of: home))

        // The show in the third place is watched on: the row's order puts its next episode first.
        var titles = server.continueWatchingItems
        titles[2] = title(2, episode: 4, position: 0, watched: justNow)
        read(titles, of: home)

        XCTAssertEqual(focusedCard(of: home), 0, "focus is on the show's card, which the row's order puts first")
        XCTAssertTrue(card(0, of: home) === first, "which is the card that was there")
        let words = self.words(onCard: 0, of: home)
        XCTAssertTrue(words.contains(names[2]) && words.contains(line(episode: 4, position: 0)), "given the show's next episode: \(words)")
    }

    // MARK: - A list that lands shorter

    /// The titles after the one in focus leave a row that stands at its end: the row is brought back inside
    /// its list, so no empty places stand where they were. tvOS does this itself for a list that is given fewer
    /// cards in place (seen: the row needs no line of its own for it), and this holds it to that.
    func test_aShorterList_underARowAtItsEnd_bringsTheRowBackInsideItsList() throws {
        let home = try openedHome()
        try focus(card: 9, of: home)   // the row's last card: the row goes to its end
        try focus(card: 6, of: home)   // and the first card it shows there
        XCTAssertEqual(offset(of: home), 6 * pitch, accuracy: 1, "premise: the row is at its end, its last four cards on screen")
        let card = try XCTUnwrap(self.card(6, of: home))

        read(Array(server.continueWatchingItems.prefix(7))) { self.cards(of: home) == 7 }
        rest()

        XCTAssertEqual(focusedCard(of: home), 6)
        XCTAssertEqual(focusedView(of: home)?.isDescendant(of: card), true, "focus is on the card it was on")
        XCTAssertEqual(offset(of: home), 3 * pitch, accuracy: 1, "and the row ends with its last card: it does not stand past it")
    }

    // MARK: - What has to hold for the cards to be kept

    /// The row's cards have to be its old titles, one for one. Where they are not, nothing is kept in place and
    /// the row is drawn as it was before the change: reloaded, in the dissolve a reload always had.
    func test_aRowWhoseCardsAreNotItsOldTitles_isNotKeptInPlace_andIsDrawnAsBefore() throws {
        let (row, list, titles) = try rowAtRest()
        let nine = Array(titles.dropLast())

        XCTAssertFalse(row.remediaKeepPlace(from: nine, to: titles), "nine old titles are not the row's ten cards")
        XCTAssertEqual(dissolves(of: list), [], "and nothing was done")

        // As the page hands a row its titles and then what it holds: this row was last told nine.
        row.remediaTitles = nine
        row.remediaTitles = Array(titles.reversed())
        row.configure(kind: .continueWatching, realCount: 10, hasSkeleton: false, contentToken: -1, initialOffset: 0)
        XCTAssertEqual(dissolves(of: list), [0.35], "the row is drawn as before")
    }

    /// And the row's count has to be its new titles'.
    func test_aRowWhoseCountIsNotItsNewTitles_isNotKeptInPlace_andIsDrawnAsBefore() throws {
        let (row, list, titles) = try rowAtRest()
        let nine = Array(titles.dropLast())

        XCTAssertFalse(row.remediaKeepPlace(from: titles, to: nine), "nine new titles are not the ten the row counts")
        XCTAssertEqual(dissolves(of: list), [], "and nothing was done")

        // The row is told nine titles, and that it holds ten.
        row.remediaTitles = nine
        row.configure(kind: .continueWatching, realCount: 10, hasSkeleton: false, contentToken: -1, initialOffset: 0)
        XCTAssertEqual(dissolves(of: list), [0.35], "the row is drawn as before")
    }

    // MARK: - In the order of a title that was played

    // That tvOS makes the move the row asks for is walked, not tested. The test's own page makes no focus move
    // that code asks for once a page was presented over it and dismissed: not the row's, asked up to three times
    // in a trial, nor the page's own `focusRow`. Why is not known. The app does make it: seen
    // with the remote on 2026-11-22, in a tvOS 27.2 simulator.
    // With a server late to answer, focus came back to the card the episode was started from, in a row scrolled
    // by three; when the titles landed the row dissolved once, and focus was on its first card, the show's next
    // episode, the row at its start. With a fast server the titles landed before focus was back on the row: the
    // row was drawn as before the change, and tvOS put focus on its first card all the same.
    // So the first two of these hold what a unit test can: what the row does with its cards, what it asks for,
    // and where it leaves the card in focus.

    /// A page is presented over Home from a card, as a player is, and dismissed; focus is back on the card; and
    /// only then, as long after as a server's answer takes, do the new titles land. The row keeps its cards,
    /// each given the title now in its place in the row's own dissolve; it goes to its start, where its title's
    /// card is, and asks for focus there; and the card in focus is on screen. tvOS's own move after a dismissed
    /// full-screen page is walked, not tested (the note above).
    func test_backFromAPageOverHome_theRowKeepsItsCards_andAsksForFocusOnItsTitlesNewPlace() throws {
        RemediaMotion.isReduced = { false }
        let home = try openedHome()
        try focus(card: 5, of: home)
        playedAndBack(on: 5, of: home)
        let was = try rowWatch(of: home)

        var titles = server.continueWatchingItems
        titles[5] = title(5, episode: 7, position: 0, watched: justNow)
        read(titles) { self.row(of: home)?.remediaTitles?.first == AnyHashable(self.ref("show-5")) }

        try keptItsPlace(home, since: was, "Home")
    }

    /// The same on a library's own Continue Watching row, which its page reads again when a watch state has
    /// changed. Here too tvOS's own move after a dismissed full-screen page is walked, not tested: what was
    /// seen on 2026-11-22 is Home's row, and a library's row is the same row's code.
    func test_backFromAPageOverALibrarysPage_theRowKeepsItsCards_andAsksForFocusOnItsTitlesNewPlace() throws {
        RemediaMotion.isReduced = { false }
        let library = try openedLibrary()
        try focus(card: 5, of: library)
        playedAndBack(on: 5, of: library)
        let was = try rowWatch(of: library)

        var titles = (0..<10).map { title($0) }
        titles[5] = title(5, episode: 7, position: 0, watched: justNow)
        libraryRows(watching: titles)
        NotificationCenter.default.post(name: .watchStateChanged, object: nil)   // as a player's stop does
        XCTAssertTrue(turn { self.row(of: library)?.remediaTitles?.first == AnyHashable(self.ref("show-5")) },
                      "the page never showed what the server lists now")

        try keptItsPlace(library, since: was, "a library")
    }

    /// Titles that land in the instant after the page over the row has gone meet tvOS still giving focus back,
    /// and where focus ends then is tvOS's to say (the log has what a run met). Whatever card has it is on
    /// screen: the row never stands away from the card in focus.
    func test_titlesThatLandInTheInstantAPageOverTheRowHasGone_leaveTheCardInFocusOnScreen() throws {
        RemediaMotion.isReduced = { false }
        let home = try openedHome()
        try focus(card: 5, of: home)
        playedAndBack(on: 5, of: home, resting: false)
        let list = try XCTUnwrap(row(of: home)?.rowCollectionView)

        var titles = server.continueWatchingItems
        titles[5] = title(5, episode: 7, position: 0, watched: justNow)
        read(titles) { self.row(of: home)?.remediaTitles?.first == AnyHashable(self.ref("show-5")) }
        note("Home at once, as the titles land", home)
        rest()
        note("Home at once, half a second on", home)

        let whole = turn {
            guard let focused = self.focusedCard(of: home), let card = self.card(focused, of: home) else {
                home.window.makeKey()   // the app's own window can take key back, and focus goes with it
                return false
            }
            return list.bounds.contains(card.frame)
        }
        XCTAssertTrue(whole, "the card in focus is whole on screen (focus on \(String(describing: focusedCard(of: home))), the row at \(offset(of: home)))")
    }

    // MARK: - Helpers

    private typealias Home = (window: UIWindow, page: HomeViewController, list: UICollectionView)

    private func ref(_ id: String) -> MediaItemRef { MediaItemRef(providerID: server.id, itemID: id) }

    /// Title `index` of the row as the server lists it: every third a film, the others an episode of season 2 of
    /// a show of its own. `episode` is the episode's number (the title's place and one, unless said), `position`
    /// how far in it was left (0: not started), and `watched` when (an hour earlier for each place, unless said).
    private func title(_ index: Int, episode: Int? = nil, position: TimeInterval = 1200, watched: Date? = nil) -> MediaItem {
        let isFilm = index % 3 == 1
        let number = episode ?? index + 1
        return MediaItem(
            ref: ref(isFilm ? "film-\(index)" : "show-\(index)-e\(number)"), kind: isFilm ? .movie : .episode,
            title: isFilm ? names[index] : "Episode \(number)", sortTitle: nil, overview: nil, year: 2024, runtime: 2400,
            parentRef: isFilm ? nil : ref("show-\(index)-s2"), grandparentRef: isFilm ? nil : ref("show-\(index)"),
            seriesTitle: isFilm ? nil : names[index], episodeNumber: isFilm ? nil : number, seasonNumber: isFilm ? nil : 2,
            childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: position, isFavorite: false,
                                      lastViewedAt: watched ?? Date(timeIntervalSince1970: 1_000_000 - Double(index) * 3600)),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil,
            grandparentArtwork: nil)
    }

    /// What a card's line says of an episode of season 2, or of a film, left at `position` of its forty minutes.
    private func line(episode: Int?, position: TimeInterval) -> String {
        RemediaProgressLine.text(season: episode.map { _ in 2 }, episode: episode, runtime: 2400, position: position,
                                 inContinueWatching: true)
    }

    private func signIn() throws {
        let account = JellyfinSession.Account(
            serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "scope-test",
            serverName: "Den", userID: "u1", userName: "scott")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
    }

    /// Home on the simulator's screen, on a server with ten titles in Continue Watching, or the first `count` of
    /// them, and a film library's newest under them.
    private func openedHome(watching count: Int = 10) throws -> Home {
        server.continueWatchingItems = (0..<count).map { title($0) }
        server.libraryList = [MediaLibrary(id: "films", providerID: server.id, title: "Films", kind: .movies)]
        server.hubsByLibrary = ["films": [newest]]
        MediaProviderRegistry.shared.register(server)
        try signIn()
        let store = ServerDataStore.shared
        store.reload()
        XCTAssertTrue(turn { !store.isLoading && store.homeRows.map(\.items.count) == [count, 8] },
                      "premise: Continue Watching, then the library's newest")
        return try shown(HomeViewController(mode: .home))
    }

    /// The film library's own page on the simulator's screen: its Continue Watching row lists the ten titles,
    /// over its newest and its list.
    private func openedLibrary() throws -> Home {
        let library = MediaLibrary(id: "films", providerID: server.id, title: "Films", kind: .movies)
        server.libraryList = [library]
        server.libraryItems = newest.items
        libraryRows(watching: (0..<10).map { title($0) })
        for one in [RemediaLibrarySwitch.moviesContinueWatching, .showsContinueWatching] {   // a library's own Continue Watching row is off unless switched on
            one.set(true)
            addTeardownBlock { @MainActor in UserDefaults.standard.removeObject(forKey: one.key) }
        }
        MediaProviderRegistry.shared.register(server)
        return try shown(HomeViewController(mode: .library(key: library.settingsKey, title: library.title), providerLibrary: library))
    }

    /// What the server lists for the film library from now on: `titles` in its Continue Watching, and its newest.
    private func libraryRows(watching titles: [MediaItem]) {
        server.hubsByLibrary["films"] = [MediaHub(id: "films.continueWatching", providerID: server.id, title: "Continue Watching",
                                                  style: .shelf, items: titles), newest]
    }

    /// The film library's newest: eight films nobody has started.
    private var newest: MediaHub {
        let films = (0..<8).map { index in
            MediaItem(
                ref: ref("new-\(index)"), kind: .movie, title: "Film \(index + 1)", sortTitle: nil, overview: nil, year: 2025,
                runtime: 6000, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil,
                grandparentArtwork: nil)
        }
        return MediaHub(id: "films.recentlyAdded", providerID: server.id, title: "Recently Added in Films", style: .shelf, items: films)
    }

    /// `page` on the simulator's screen, once it shows its Continue Watching row and has been told that it appeared.
    private func shown(_ page: HomeViewController) throws -> Home {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = page
        window.makeKeyAndVisible()
        keepKey(window, from: appWindow)
        addTeardownBlock { @MainActor [weak page] in
            // A card that was pressed leaves a page saying it could not play, which holds focus up for the next test.
            let shown = Date().addingTimeInterval(3)
            while page?.presentedViewController?.isBeingPresented == true, Date() < shown { try? await Task.sleep(for: .milliseconds(20)) }
            page?.dismiss(animated: false)
            window.rootViewController = nil
            window.isHidden = true
            appWindow?.makeKey()
            // The page lives on for a moment (the tasks it starts as it loads hold it), and follows the store
            // meanwhile: a later test's sign-in would reach it.
            let gone = Date().addingTimeInterval(5)
            while page != nil, Date() < gone { try? await Task.sleep(for: .milliseconds(20)) }
        }
        let list = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UICollectionView }.first)
        let home: Home = (window, page, list)
        XCTAssertTrue(turn { self.row(of: home) != nil }, "premise: the page shows its Continue Watching row")
        // The row lays out its cards when the screen next updates: a page that has appeared has been through that.
        let probe = ShelfPlaceAppearance()
        page.addChild(probe)
        page.view.addSubview(probe.view)
        probe.didMove(toParent: page)
        XCTAssertTrue(turn { probe.appeared }, "premise: the page was told that it appeared")
        probe.willMove(toParent: nil)
        probe.view.removeFromSuperview()
        probe.removeFromParent()
        return home
    }

    /// Keeps `window` key for as long as it is on screen: UIKit hands key back to the app's own window now and
    /// then, a few milliseconds after `window` took it, and focus goes with it.
    private func keepKey(_ window: UIWindow, from appWindow: UIWindow?) {
        guard let appWindow else { return }
        let watching = NotificationCenter.default.addObserver(forName: UIWindow.didBecomeKeyNotification, object: appWindow, queue: nil) { _ in
            DispatchQueue.main.async { if !window.isHidden { window.makeKey() } }
        }
        addTeardownBlock { NotificationCenter.default.removeObserver(watching) }
    }

    /// The server lists `titles` in Continue Watching from now on, and the app reads its servers again, as it does
    /// once a player has closed. Returns in the turn of the main queue in which `landed` came to hold.
    private func read(_ titles: [MediaItem], landed: () -> Bool) {
        server.continueWatchingItems = titles
        ServerDataStore.shared.reload()
        XCTAssertTrue(turn(until: landed), "the page never showed what the server lists now")
    }

    /// The same, for a test that reads the row wherever it then stands: it returns once the page has drawn its
    /// rows again for what the server lists, and half a second has passed.
    private func read(_ titles: [MediaItem], of home: Home) {
        let applies = home.page.remediaPageApplies, store = ServerDataStore.shared
        let listed = Set(titles.map(\.ref.itemID))
        read(titles) { Set(store.homeRows.first?.items.map(\.ref.itemID) ?? []) == listed && home.page.remediaPageApplies > applies }
        rest()
    }

    /// Sends focus to card `index` of the row, and waits for it to land there.
    private func focus(card index: Int, of home: Home) throws {
        let row = try XCTUnwrap(self.row(of: home))
        let section = try XCTUnwrap(home.list.indexPath(for: row)?.section)
        let landed = turn {
            if row.focusedItemIndex() == index { return true }
            home.window.makeKey()   // the app's own window can take key back, and focus goes with it
            row.armFocusRestore(on: index)
            _ = home.page.focusRow(section)
            return false
        }
        XCTAssertTrue(landed, "premise: focus is on card \(index) (it is on \(String(describing: row.focusedItemIndex())))")
    }

    /// A page is presented over `home`'s from the card in focus, as a player is over the page its title was
    /// started from, and dismissed: focus is back on the card. Then half a second passes, unless `resting` is
    /// false: a server's answer takes its time, and tvOS has done giving focus back by then.
    private func playedAndBack(on card: Int, of home: Home, resting: Bool = true) {
        let player = UIViewController()
        player.modalPresentationStyle = .fullScreen   // as the player's page is
        let button = UIButton(type: .system)
        button.frame = CGRect(x: 200, y: 200, width: 400, height: 120)
        player.view.addSubview(button)
        home.page.present(player, animated: false)
        XCTAssertTrue(turn { player.viewIfLoaded?.window != nil && self.focusedCard(of: home) == nil },
                      "premise: the page over it has the screen, and focus has left the row")
        player.dismiss(animated: false)
        XCTAssertTrue(turn { home.page.presentedViewController == nil && self.focusedCard(of: home) == card },
                      "premise: focus is back on the card the title was started from (it is on \(String(describing: focusedCard(of: home))))")
        guard resting else { return }
        rest()
        XCTAssertEqual(focusedCard(of: home), card, "premise: focus rests on the card the title was started from")
    }

    /// The page's Continue Watching row as it stands after `playedAndBack(on: 5, of:)`, watched from now on.
    private func rowWatch(of home: Home) throws -> ShelfPlaceRowWatch {
        let row = try XCTUnwrap(self.row(of: home))
        XCTAssertEqual(offset(of: home), 2 * pitch, accuracy: 1, "premise: the row is scrolled two cards on, the card in focus in its fourth place")
        return ShelfPlaceRowWatch(row)
    }

    /// What a unit test can hold of a row whose titles landed after the page over it had gone: for the two tests
    /// in the order of a title that was played, called in the turn the titles landed. The show whose episode was
    /// played from the sixth card is the row's first title now, and the five before it are each one place on.
    /// It holds whether or not tvOS makes the move the row asks for.
    private func keptItsPlace(_ home: Home, since was: ShelfPlaceRowWatch, _ whose: String) throws {
        let row = try XCTUnwrap(self.row(of: home)), list = try XCTUnwrap(row.rowCollectionView)
        XCTAssertEqual(dissolves(of: list), [RemediaMotion.quick],
                       "the cards are given their titles in the row's own dissolve: the row is not reloaded, whose dissolve is 0.35 s")
        note("\(whose), as the titles land", home)
        rest()

        let order = [5, 0, 1, 2, 3, 4, 6, 7, 8, 9]   // the title each place shows now
        let kept = order.indices.filter { was.cards[$0] != nil && card($0, of: home) != nil }
        XCTAssertGreaterThanOrEqual(kept.count, 2, "premise: cards that were whole on screen are still there (\(kept))")
        for place in kept {
            XCTAssertTrue(card(place, of: home) === was.cards[place], "the card in place \(place) is the card that was there")
            let shows = words(onCard: place, of: home)
            XCTAssertTrue(shows.contains(names[order[place]]), "and it shows the title now in its place: \(shows)")
        }
        let focused = try XCTUnwrap(focusedCard(of: home), "a card of the row is in focus")
        let frame = try XCTUnwrap(card(focused, of: home)).frame
        XCTAssertTrue(list.bounds.contains(frame), "and it is whole on screen (card \(focused), the row at \(offset(of: home)))")

        // What the row asked for: focus on its title's new place, the row's first card. It went to its start to
        // show that card as it asked. The place itself cannot be read back here: the test's own page spends what
        // the row asked for though it makes no move (seen in a break run, with the place asked for one too far).
        // Where a tvOS leaves it asked for, it is that place.
        let wentTo = was.wentTo
        XCTAssertTrue(wentTo.contains(where: { abs($0) < 1 }),
                      "the row went to its start, where its title's card is, as it asked for focus there (it went to \(wentTo))")
        row.prepareFocusRestoreLayout(on: 0)   // its first cards on screen: the row names the card it asks for only once that card is there
        let still = (row.preferredFocusEnvironments.first as? UICollectionViewCell).flatMap { list.indexPath(for: $0)?.item }   // reading it spends it
        NSLog("%@", "RemediaShelfPlaceTests, \(whose): focus on card \(focused), cards kept in places \(kept); the row went to \(wentTo) "
              + "and still asks for \(String(describing: still))")
        if focused == 0 {
            XCTAssertNil(still, "tvOS made the move, and nothing is left asked for")
        } else if let still {
            XCTAssertEqual(still, 0, "the place the row still asks for is its title's new place")
        }
        let first = words(onCard: 0, of: home)
        XCTAssertTrue(first.contains(names[5]) && first.contains(line(episode: 7, position: 0)), "whose card is the show's next episode: \(first)")
    }

    /// Says in the test run's log where the row stands, so what a run met is on record whatever a test holds it to.
    private func note(_ when: String, _ home: Home) {
        let dissolving = (row(of: home)?.rowCollectionView).map { dissolves(of: $0) } ?? []
        NSLog("%@", "RemediaShelfPlaceTests, \(when): focus on card \(String(describing: focusedCard(of: home))), the row at "
              + "\(offset(of: home)), dissolves \(dissolving), its window key \(home.window.isKeyWindow)")
    }

    /// Home's Continue Watching row with focus on its third card, at rest: the row, its list of cards and the
    /// ten titles it was told.
    private func rowAtRest() throws -> (row: ShelfRowCell, list: UICollectionView, titles: [AnyHashable]) {
        let home = try openedHome()
        try focus(card: 2, of: home)
        let row = try XCTUnwrap(self.row(of: home)), list = try XCTUnwrap(row.rowCollectionView)
        XCTAssertTrue(turn { self.dissolves(of: list).isEmpty }, "premise: the row is at rest")
        return (row, list, try XCTUnwrap(row.remediaTitles))
    }

    /// Sends focus to another row of the page than Continue Watching, as Up or Down does, and says what took it.
    private func focusAnotherRow(of home: Home) throws -> UIView {
        let row = try XCTUnwrap(self.row(of: home))
        let own = try XCTUnwrap(home.list.indexPath(for: row)?.section)
        let others = (0..<home.list.numberOfSections).filter { $0 != own }
        var landed: UIView?
        turn {
            for section in others {
                home.window.makeKey()
                _ = home.page.focusRow(section)
                if let view = self.focusedView(of: home), view.isDescendant(of: home.list), !view.isDescendant(of: row) {
                    landed = view
                    return true
                }
            }
            return false
        }
        return try XCTUnwrap(landed, "premise: focus is on another row of the page")
    }

    /// The page's Continue Watching row.
    private func row(of home: Home) -> ShelfRowCell? {
        views(ShelfRowCell.self, in: home.list).first { !views(ContinueWatchingCell.self, in: $0).isEmpty }
    }

    private func card(_ index: Int, of home: Home) -> UICollectionViewCell? {
        row(of: home)?.rowCollectionView.cellForItem(at: IndexPath(item: index, section: 0))
    }

    /// What card `index` says: its title's name, and its line.
    private func words(onCard index: Int, of home: Home) -> [String] {
        card(index, of: home).map { views(UILabel.self, in: $0).compactMap(\.text).filter { !$0.isEmpty } } ?? []
    }

    private func focusedCard(of home: Home) -> Int? { row(of: home)?.focusedItemIndex() }

    private func focusedView(of home: Home) -> UIView? {
        UIFocusSystem.focusSystem(for: home.page.view)?.focusedItem as? UIView
    }

    private func offset(of home: Home) -> CGFloat { row(of: home)?.rowCollectionView.contentOffset.x ?? -1 }

    private func cards(of home: Home) -> Int { row(of: home)?.rowCollectionView.numberOfItems(inSection: 0) ?? -1 }

    /// The lengths of the dissolves under way on `view`: a dissolve is a transition on its view's own layer.
    private func dissolves(of view: UIView) -> [TimeInterval] {
        (view.layer.animationKeys() ?? []).compactMap { view.layer.animation(forKey: $0) as? CATransition }.map(\.duration)
    }

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        root.subviews.flatMap { view -> [T] in (view as? T).map { [$0] } ?? views(type, in: view) }
    }

    /// Turns the main run loop until `holds`, `seconds` at most, and says whether it came to hold. It is asked
    /// after each thing the loop does, so what is read right after is read in the turn it came to hold in.
    @discardableResult
    private func turn(within seconds: TimeInterval = 5, until holds: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !holds() {
            guard Date() < end else { return false }
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
        return true
    }

    /// Half a second of the main run loop: what was begun has ended, and what was not begun has not happened.
    private func rest() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    }
}
