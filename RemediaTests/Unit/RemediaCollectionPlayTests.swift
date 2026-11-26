// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia

/// A collection's Play button names the film it starts: "Resume (film) · 48m left" for a film in
/// progress, "Play (film)" for the next one not watched, "Play Again" once all are. The film is
/// chosen in the order the page shows the collection's titles, the button is right again after
/// playback, and a title too long for the button never costs it its action word.
@MainActor
final class RemediaCollectionPlayTests: XCTestCase {
    private let server = "jellyfin:collection-play"

    // MARK: - Stand-ins

    /// A film of a stand-in collection, `minutes` long. `at` is how many minutes in it was left.
    private func film(_ index: Int, _ name: String, year: Int? = 2001, minutes: Double = 120, played: Bool = false,
                      at: Double = 0, seen: TimeInterval = 1_000_000, kind: MediaKind = .movie) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: server, itemID: "film-\(index)"), kind: kind,
            title: name, sortTitle: nil, overview: nil, year: year, contentRating: nil,
            runtime: kind == .movie ? minutes * 60 : nil, parentRef: nil, grandparentRef: nil,
            episodeNumber: nil, seasonNumber: nil, childProgress: kind == .show ? ChildProgress(played: 4, total: 10) : nil,
            userState: MediaUserState(isPlayed: played, viewOffset: at * 60, isFavorite: false,
                                      lastViewedAt: played || at > 0 ? Date(timeIntervalSince1970: seen) : nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    /// Three films of one made-up series: the first `watched` are watched, and the one after them was
    /// left `at` minutes in (0: not started).
    private func trilogy(watched: Int = 1, at: Double = 72) -> [MediaItem] {
        ["Night Ferry", "Night Ferry: The Crossing", "Night Ferry: Last Light"].enumerated().map { index, name in
            film(index, name, year: 2001 + index * 2, played: index < watched, at: index == watched ? at : 0)
        }
    }

    private func box() -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: server, itemID: "box"), kind: .collection,
            title: "Night Ferry Collection", sortTitle: nil, overview: nil, year: nil, contentRating: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    private func eventually(_ seconds: Double = 5, _ holds: @MainActor () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !holds(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func views<V: UIView>(_ kind: V.Type, in root: UIView) -> [V] {
        root.subviews.flatMap { [$0 as? V].compactMap { $0 } + views(kind, in: $0) }
    }

    // MARK: - The rule

    /// A film in progress is named with the time it has left, in the words a card's line uses.
    func test_aFilmInProgress_isNamed_withItsTimeLeft() {
        XCTAssertEqual(RemediaCollection.playTitle(trilogy()), "Resume Night Ferry: The Crossing · 48m left")
        XCTAssertEqual(RemediaCollection.playTitle(trilogy(at: 18)), "Resume Night Ferry: The Crossing · 1h 42m left")

        var short = trilogy()
        short[1] = film(1, "Night Ferry: The Crossing", minutes: 5, at: 4.2)
        XCTAssertEqual(RemediaCollection.playTitle(short), "Resume Night Ferry: The Crossing",
                       "under a minute left names no time, as on a card")
    }

    /// Once that film is finished the button moves on to the next one not watched, which has no
    /// time left to say, and Play starts the collection's films at that film.
    func test_afterAFinishedFilm_theNextOneIsNamed_andIsWhatPlayStarts() {
        let two = trilogy(watched: 2, at: 0)
        XCTAssertEqual(RemediaCollection.playTitle(two), "Play Night Ferry: Last Light")
        XCTAssertEqual(RemediaCollection.start(two), .films(two, from: 2))

        XCTAssertEqual(RemediaCollection.playTitle(trilogy(watched: 3, at: 0)), "Play Again")

        var withASeries = trilogy(watched: 1, at: 0)
        withASeries[1] = film(1, "Night Ferry: The Series", kind: .show)
        XCTAssertEqual(RemediaCollection.playTitle(withASeries), "Play Night Ferry: The Series",
                       "a series is named, and has no time left to say")
        XCTAssertEqual(RemediaCollection.start(withASeries), .alone(withASeries[1]))
    }

    /// Past twelve titles the page shows a row for each decade. A server's order is not always by
    /// year, and the film that follows is the next one on the page, which is also where Play's
    /// list carries on.
    func test_theNextFilm_goesByTheOrderThePageShows() {
        // The server lists a film of 1999 second, among the films of the 1980s.
        let years = [1981, 1999] + Array(1982...1989) + [1991, 1992, 1993, 1994]
        let listed = years.enumerated().map { film($0.offset, "Late Show \($0.element)", year: $0.element, played: $0.offset == 0) }
        let shown = RemediaCollection.shown(listed)
        XCTAssertEqual(RemediaCollection.rows(listed).count, 2, "premise: a row for each decade")
        XCTAssertEqual(shown.prefix(3).map(\.title), ["Late Show 1981", "Late Show 1982", "Late Show 1983"])
        XCTAssertEqual(listed[1].title, "Late Show 1999", "premise: the server's second title is on the page's second row")

        XCTAssertEqual(RemediaCollection.playTitle(listed), "Play Late Show 1982", "the next film on the page")
        XCTAssertEqual(RemediaCollection.start(listed), .films(shown, from: 1), "and the list plays on in the page's order")
        XCTAssertEqual(RemediaCollectionPage.playTarget(listed)?.title, "Late Show 1982")
    }

    /// A sentence too long for the button gives its time left up first, so the film keeps its
    /// whole name. A name too long by itself is cut at its end, and the action word stays.
    func test_aTitleTooLongForTheButton_keepsItsName_thenItsActionWord() {
        let members = trilogy()   // "Resume Night Ferry: The Crossing · 48m left" is 43 characters
        func words(room: Int) -> String { RemediaCollection.playTitle(members, fits: { $0.count <= room }) }

        XCTAssertEqual(words(room: 43), "Resume Night Ferry: The Crossing · 48m left")
        XCTAssertEqual(words(room: 42), "Resume Night Ferry: The Crossing", "the time left gives way before the name")
        XCTAssertEqual(words(room: 32), "Resume Night Ferry: The Crossing")
        XCTAssertEqual(words(room: 31), "Resume Night Ferry: The Crossi…", "then the name is cut at its end")
        XCTAssertEqual(words(room: 20), "Resume Night Ferry…", "a cut leaves no space or mark before the dots")
        XCTAssertEqual(words(room: 3), "Resume Night Ferry: The Crossing", "with room for nothing the button cuts as it did")

        let next = trilogy(watched: 2, at: 0)
        XCTAssertEqual(RemediaCollection.playTitle(next, fits: { $0.count <= 20 }), "Play Night Ferry: L…")

        var marked = trilogy()
        marked[1] = film(1, "¡Night Ferry! The Crossing", at: 72)
        XCTAssertEqual(RemediaCollection.playTitle(marked, fits: { $0.count <= 20 }), "Resume ¡Night Ferry…",
                       "a mark the name begins with is part of the name")
    }

    // MARK: - The real button

    /// The header's cell, as wide as the page lays it out, and its Play button's label.
    private func header(_ members: [MediaItem]) throws -> (cell: RemediaCollectionHeaderCell, play: HeroPillButton, label: UILabel) {
        let cell = RemediaCollectionHeaderCell(frame: CGRect(x: 0, y: 0, width: 1760, height: 494))
        cell.configure(collection: box(), members: members)
        cell.layoutIfNeeded()
        let play = try XCTUnwrap(views(HeroPillButton.self, in: cell).first, "the header has a Play button")
        return (cell, play, try XCTUnwrap(views(UILabel.self, in: play).first))
    }

    /// In the real button a film in progress has its time left, and a title far too long is cut by
    /// the rule and not by the button, which cuts at the end of whatever it is handed.
    func test_theRealButton_saysTheTimeLeft_andCutsNoWordsItself() throws {
        let named = try header(trilogy())
        XCTAssertEqual(named.cell.playTitle, "Resume Night Ferry: The Crossing · 48m left")
        XCTAssertGreaterThanOrEqual(named.label.bounds.width, named.label.intrinsicContentSize.width - 0.5)

        var long = trilogy()
        long[1] = film(1, String(repeating: "Night Ferry and the Long Way Round ", count: 4), at: 72)
        let cut = try header(long)
        XCTAssertTrue(cut.cell.playTitle.hasPrefix("Resume Night Ferry and the Long Way Round"), cut.cell.playTitle)
        XCTAssertTrue(cut.cell.playTitle.hasSuffix("…"), cut.cell.playTitle)
        XCTAssertGreaterThanOrEqual(cut.label.bounds.width, cut.label.intrinsicContentSize.width - 0.5,
                                    "the button cut \"\(cut.cell.playTitle)\" again")
        XCTAssertEqual(cut.play.accessibilityLabel, RemediaCollection.playTitle(long), "VoiceOver hears the whole of it")
    }

    /// In every language the app carries: a short title has its time left in the button, and a long
    /// one is cut with the action word whole, wherever that language puts it (German and Dutch put
    /// a word after the title, where a button that cuts at its end would lose it).
    func test_inEveryLanguage_theButtonKeepsItsActionWord_andAShortTitleItsTimeLeft() throws {
        let real = try header(trilogy())
        func drawnWhole(_ words: String) -> Bool {
            real.play.title = words
            real.cell.layoutIfNeeded()
            return real.label.bounds.width >= real.label.intrinsicContentSize.width - 0.5
        }
        XCTAssertFalse(drawnWhole(String(repeating: "Night Ferry ", count: 12)), "premise: words the button has no room for are found cut")

        var long = trilogy()
        long[1] = film(1, String(repeating: "Night Ferry and the Long Way Round ", count: 4), at: 72)
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        for language in languages {
            // English is the catalog's key: the built app holds no entry for it.
            let bundle = language == "en" ? Bundle.main
                : try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            let resume = bundle.localizedString(forKey: "Resume %@", value: "Resume %@", table: nil).components(separatedBy: "%@")
            XCTAssertEqual(resume.count, 2, "\(language): premise")

            let short = RemediaCollection.playTitle(trilogy(), in: bundle, fits: RemediaCollectionHeaderCell.fitsPlay)
            let whole = RemediaCollection.playTitle(trilogy(), in: bundle)
            XCTAssertEqual(short, whole, "\(language): a title of 25 letters has its time left")
            XCTAssertNotEqual(whole, String(format: resume.joined(separator: "%@"), "Night Ferry: The Crossing"), "\(language): premise")
            XCTAssertTrue(language == "en" || !whole.hasSuffix(" left"), "\(language) shows the English: \(whole)")
            XCTAssertTrue(drawnWhole(short), "\(language): \"\(short)\" is cut")

            let cut = RemediaCollection.playTitle(long, in: bundle, fits: RemediaCollectionHeaderCell.fitsPlay)
            XCTAssertTrue(cut.hasPrefix(resume[0] + "Night Ferry and the Long Way Round"), "\(language): \(cut)")
            XCTAssertTrue(cut.hasSuffix("…" + resume[1]), "\(language): the action word is whole: \(cut)")
            XCTAssertTrue(drawnWhole(cut), "\(language): \"\(cut)\" is cut again by the button")
        }
    }

    // MARK: - The page

    private typealias Opened = (page: HomeViewController, list: UICollectionView, server: StubMediaProvider)

    /// A collection's page on screen, on a stand-in server that holds `members`.
    private func opened(_ members: [MediaItem]) async throws -> Opened {
        let stub = StubMediaProvider(id: server, kind: .jellyfin)
        stub.childrenByParent["box"] = members
        MediaProviderRegistry.shared.register(stub)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: stub.id) }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = HomeViewController(mode: .collection(box()))
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            page.dismiss(animated: false)
            window.isHidden = true
        }
        let list = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UICollectionView }.first)
        await eventually { self.playWords(of: list) != nil }
        return (page, list, stub)
    }

    private func playButton(of list: UICollectionView) -> RemediaCollectionHeaderCell? {
        list.layoutIfNeeded()
        return list.cellForItem(at: IndexPath(item: 0, section: 0)) as? RemediaCollectionHeaderCell
    }

    private func playWords(of list: UICollectionView) -> String? { playButton(of: list)?.playTitle }

    /// Back from playback the button says what is next now: the time left of the film that was
    /// left part way, the next film once that one is finished, and a replay once all are.
    func test_backFromPlayback_theButtonSaysWhatIsNextNow() async throws {
        let page = try await opened(trilogy(watched: 1, at: 0))
        XCTAssertEqual(playWords(of: page.list), "Play Night Ferry: The Crossing")

        for (members, words) in [(trilogy(watched: 1, at: 72), "Resume Night Ferry: The Crossing · 48m left"),
                                 (trilogy(watched: 2, at: 0), "Play Night Ferry: Last Light"),
                                 (trilogy(watched: 3, at: 0), "Play Again")] {
            page.server.childrenByParent["box"] = members
            NotificationCenter.default.post(name: .watchStateChanged, object: nil)
            await eventually { self.playWords(of: page.list) == words }
            XCTAssertEqual(playWords(of: page.list), words)
        }
    }

    /// The button names the film it starts, so Play starts that film and asks nothing about
    /// another. A first film that is being watched again, with films after it not watched, was
    /// answered with a sheet that offered to continue with one of those.
    func test_theFirstFilmWatchedAgain_isStarted_withNoQuestionAboutAnotherFilm() async throws {
        var again = trilogy(watched: 1, at: 0)
        again[0] = film(0, "Night Ferry", played: true, at: 72)
        let page = try await opened(again)
        XCTAssertEqual(playWords(of: page.list), "Resume Night Ferry · 48m left", "premise: the film watched again is the one named")
        let asked = Asked()
        page.server.detailResultFor = { ref in
            asked.add(ref.itemID)
            throw MediaProviderError.notFound
        }
        await eventually { page.page.viewIfLoaded?.window != nil && page.page.presentedViewController == nil }

        playButton(of: page.list)?.onPlay?()

        await eventually(3) { asked.ids.contains("film-0") || page.page.presentedViewController is UIAlertController }
        let sheet = page.page.presentedViewController as? UIAlertController
        XCTAssertNil(sheet?.actions.first { $0.title?.contains("Last Light") == true || $0.title?.contains("The Crossing") == true },
                     "Play asked about another film: \(sheet?.actions.compactMap(\.title) ?? [])")
        XCTAssertEqual(asked.ids.first, "film-0", "Play starts the film it names")
    }
}

/// What a stand-in server was asked for, from whatever thread asks.
private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var held: [String] = []
    var ids: [String] { lock.withLock { held } }
    func add(_ id: String) { lock.withLock { held.append(id) } }
}
