// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaDiscover.swift
//  Remedia
//
//  Discover in the Apple TV app: the page the Search tab shows while nothing is typed and a
//  Jellyfin server is signed in (`RemediaSearchPages`). With one, the sidebar has no Discover row.
//  It is the app's library page over a library that stands for Discover
//  (`RemediaDiscoverPage`), and what answers a network's page answers it: the registry hands
//  the page a `RemediaNetworkProvider`, whose two branches here give Discover its rows and an
//  empty list.
//
//  The sidebar builds the Search tab once and keeps it. So the page asks again each time the tab
//  comes back on screen (a marked line in the page's `viewDidAppear`), and its library names no
//  server: the provider is made anew for each question, of the Jellyfin server signed in then.
//
//  With Seerr connected the page has five more rows under the library's two: the lists Seerr's
//  own Discover page opens with. A title the library has is the server's own item there, and a
//  title it lacks carries a plus, or a clock once it is asked for, and opens the page with
//  Request, as on a network's page. The Networks row and the Studios row come last.
//  While the page is behind Loading, Seerr's rows get two seconds in all: a page they are not
//  ready for is drawn without them, and has them the next time it is back on screen. A page
//  that is on screen already waits for them, so a slow server takes no row off it.
//

import Combine
import UIKit

@MainActor
enum RemediaDiscover {
    /// Discover is the Search page at rest while a Jellyfin sign-in is stored. The stored one, not
    /// the registered server: at launch the sidebar is drawn before the server is registered.
    static var isOffered: Bool { JellyfinSession.account != nil }

    /// Discover's answer and its top picture, apart from the networks': a network's page opens
    /// over Discover, and each keeps its own.
    static let kept = RemediaNetworkTitles()

    /// What the page last learned of its rows. The page reads it to tell loading from empty.
    // ponytail: one value, for the one Discover page the Search tab keeps.
    static var outcome: RemediaDiscoverPage.Outcome?

    /// Whether the page has learned anything of its own rows: asked for, answered or failed. Not a page built anew,
    /// and not one that a switch of profile has emptied: `RemediaProfileGate` forgets what the page learned before the
    /// sign-in changes. When the switch then fails for want of a sign-in, the app is still the user before and the
    /// page is still drawn, with nothing asked. Its cards do not say what state such a page is in: judged by them, a
    /// page with no row of its own said it was loading, and nothing ended that until the tab was left and come back to.
    /// Read in one place, where the page hears that its cards changed. Whatever else judges the page (a recent search
    /// removed, text typed and deleted, an ask that was on its way at the switch, `PlexDataStore`'s own notices) still
    /// finds such a page loading, as it did before the page heard of its cards. That state is the gate's to end, which
    /// empties before it knows that a sign-in is kept for the user picked.
    static var knowsItsRows: Bool { outcome != nil }

    /// True while the Search tab brings Discover's page back from the results. That is no return
    /// to the tab, so the page asks the server nothing.
    static var quietReturn = false

    /// The room over Discover's list, which is under tvOS's search keys. None under a top picture:
    /// it is drawn behind the keys. With no top picture, the height of the keys, which tvOS gives
    /// the page as its top safe area, so the first row starts under them (and never less than
    /// the room over any other page with no top picture). A list at its top stays at its top
    /// when the room changes: UIKit sees to that.
    static func topInset(underATopPicture: Bool, keys: CGFloat) -> CGFloat {
        underATopPicture ? 0 : max(keys, ShellPillMetrics.contentClearance)
    }

    /// Says when a row of cards of the page at rest may have changed: the Moods row's or the Genres row's
    /// (`RemediaGenreStore`), or the Networks row's or the Studios row's, whose store tells Home with Home's own
    /// notice. Settings' Rows and Home's holiday post that notice too, which costs the page a draw of the rows it has.
    /// The cards are made of requests that can end once the page is on screen: a listing of the whole library for
    /// the first two rows, the libraries' studios for the other two. That is so after a first launch of a build with
    /// a row, after every fresh install and after a switch of profile, where no kept cards are drawn first. The page
    /// read its stores only when it was next drawn: it had no such row until the tab was left and come back to.
    /// Nothing for any other library's page.
    ///
    /// And when tvOS says the day has changed (midnight, the clock or the time zone set; an app that slept through
    /// it is told as it comes back): a mood's card and a genre's show another of their pictures each day, and a
    /// page left on screen would keep yesterday's until its rows were next drawn.
    static func cardsChanged(on library: MediaLibrary?) -> AnyPublisher<Void, Never> {
        guard RemediaDiscoverPage.isDiscover(library) else { return Empty().eraseToAnyPublisher() }
        let center = NotificationCenter.default
        return center.publisher(for: RemediaGenreStore.changedNotification)
            .merge(with: center.publisher(for: HomeRowSettings.changedNotification))
            .merge(with: center.publisher(for: UIApplication.significantTimeChangeNotification))
            .map { _ in () }
            .receive(on: DispatchQueue.main)   // a turn later, as Home hears its own: a switch of profile empties the stores one after another, and the page is told once all are emptied
            .eraseToAnyPublisher()
    }

    /// Discover's page, for the Search tab. nil while Discover is not offered.
    static func page() -> HomeViewController? {
        guard isOffered else { return nil }
        let library = RemediaDiscoverPage.library
        RemediaNetworkPage.provider = RemediaNetworkRow.provider(for:)
        RemediaSeerrSource.install()   // a title Seerr's rows hold that the library lacks is described by Seerr
        kept.forget(library.settingsKey)   // a page built anew starts from nothing
        outcome = nil
        return HomeViewController(mode: .library(key: library.settingsKey, title: library.title), providerLibrary: library)
    }

    /// Whether the page is loading, what went wrong, and whether it has nothing to show, from
    /// the rows it has drawn and its list's first page (`RemediaDiscoverPage.state`).
    static func state(rows: Int, pageZero: (loading: Bool, error: String?), recents: Bool) -> (Bool, String?, Bool) {
        // A row of tiles is a row: the networks', the studios', the genres' or the moods'.
        let state = RemediaDiscoverPage.state(rows: rows, pageZero: pageZero, outcome: outcome,
                                              networks: !RemediaNetworkStore.shared.tiles.isEmpty || RemediaGenreRow.isShown,
                                              recents: recents)
        return (state.loading, state.error, state.empty)
    }
}

extension RemediaNetworkProvider {
    /// Discover's rows: the holiday's titles while one is near, Top Unwatched Movies, Top
    /// Unwatched Shows, and Seerr's five when it is connected. Asked for when the page opens and
    /// each time it comes back on screen, so this is where the server is asked again.
    func discoverHubs(in library: MediaLibrary) async throws -> [MediaHub] {
        // A page that has drawn an answer keeps it while it asks again, and when that fails.
        var first = true
        if case .answered = RemediaDiscover.outcome { first = false }
        if first { RemediaDiscover.outcome = .asking }
        let switches = kept.switches
        do {
            let answer = try await discoverAnswer(in: library, fresh: true)
            // Another user was entered meanwhile: this answer was the user before's, and neither
            // its top picture nor its outcome is left for the next user's page.
            guard kept.switches == switches else { throw CancellationError() }
            // The top picture shows none of the titles the holiday's section features right under it
            // (a top picture does not repeat the row under it), nor the show of a featured episode,
            // whose card is the show's own picture.
            let featured = Set(answer.rows.first { $0.id == RemediaSeasons.rowID }?.items.flatMap { [$0.ref, $0.grandparentRef].compactMap { $0 } } ?? [])
            let others = answer.titles.filter { !featured.contains($0.item.ref) }
            kept.show(onTop: RemediaDiscoverPage.topPicture(of: others, day: RemediaDiscoverPage.day(Date())), of: library.settingsKey)
            RemediaDiscover.outcome = .answered(rows: answer.rows.count)
            return answer.rows.map {
                MediaHub(id: $0.id, providerID: library.providerID, title: $0.title, style: .shelf, items: $0.items)
            }
        } catch {
            if first, kept.switches == switches { RemediaDiscover.outcome = .failed(error.localizedDescription) }
            throw error
        }
    }

    /// Discover has no list under its rows. The page still asks for one, and reads off the
    /// answer whether it is loading or has failed: so this answers when the rows do, with nothing.
    func discoverList(in library: MediaLibrary) async throws -> PagedResult<MediaItem> {
        _ = try await discoverAnswer(in: library, fresh: false)
        return PagedResult(items: [], total: 0, nextPage: nil)
    }

    /// Every unwatched film and series of the libraries the sidebar shows, and the rows made of
    /// them. Then Seerr's rows: when they are ready within the page's patience while it is behind
    /// Loading, and whenever they are ready on a page that has drawn its rows.
    private func discoverAnswer(in library: MediaLibrary, fresh: Bool) async throws -> RemediaNetworkTitles.Answer {
        let page = self, key = library.settingsKey
        return try await kept.answer(of: key, fresh: fresh) {
            let drawn = await page.kept.hasDrawn(key)
            // Read first: in the first moment after launch this waits for the libraries to load.
            let asked = RemediaNetworkCatalog.libraries(try await page.shown(), of: page.server)
            // Seerr is asked while the server is, not after it has answered, and the page's patience
            // for Seerr's rows runs from here.
            let lists = Task { await page.seerr.discover() }
            let patience = await page.seerr.waiting()
            // The holiday's titles are asked of the same server, beside its unwatched ones.
            let season = Task { await page.season(in: asked) }
            let found = try await RemediaDiscoverCatalog.unplayed(in: asked, of: page.server)
            let unwatched = RemediaDiscoverPage.unwatched(among: found)
            let placing = Task { await page.seerrRows(await lists.value, own: unwatched.map(\.item)) }
            let seerrs = await page.inTime(placing, before: patience, drawn: drawn)
            let holidays = [await season.value].compactMap { $0 }
            return .init(titles: unwatched, rows: holidays + RemediaDiscoverPage.rows(of: unwatched) + (seerrs ?? []))
        }
    }

    /// The holiday's row while one is near (`RemediaSeasonRow.holiday`): its titles as the server
    /// lists them, picked by `RemediaSeasons.featured`. nil out of season, which asks the server
    /// nothing, when nothing of his is the holiday's, and when the server cannot be read: the
    /// page is then as it is out of season, and asks again the next time it is back on screen.
    private func season(in libraries: [MediaLibrary]) async -> RemediaNetworkPage.Row? {
        guard let holiday = RemediaSeasonRow.holiday(),
              let featured = await RemediaSeasonStore.read(of: holiday, in: libraries, of: server, saying: "Season", note: note)
        else { return nil }
        return RemediaSeasons.row(of: holiday, featuring: featured)
    }

    /// Seerr's rows. nil when the page draws the library's alone: no Seerr, no lists, or a
    /// server that will not say which of their titles it has. `own` are the titles the page has.
    private func seerrRows(_ lists: RemediaSeerrLists.Discovered?, own: [MediaItem]) async -> [RemediaNetworkPage.Row]? {
        guard let lists, let placed = await placed(lists.all, own: own) else { return nil }
        return RemediaSeerrRows.rows(RemediaDiscoverPage.named(lists), placed: placed) { lists.pictures?.url($0, size: $1) }
    }
}
