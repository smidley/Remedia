// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNewTitlesLook.swift
//  Remedia
//
//  The app notices a new title while it is open, which a card in the corner then tells of
//  (`RemediaNewTitleCards`). Before anything can say so, the app has to know. It reads a Jellyfin
//  server's rows at launch, on coming to the front, after a watch-state change and on sign-in,
//  and before this had no timed read: a title added while the app stayed open was on Home, and on
//  Top Shelf, at the next of those.
//
//  A look is one small request (`RemediaNewTitles`): the server's newest film or episode and how
//  many it holds. Each read of the servers' rows remembers what the server holds as it begins,
//  and starts the minute anew. A look is taken each minute after, and when the newest title or
//  the count is no longer what was remembered the rows are read again, by the app's own
//  `ServerDataStore.reload`, which Home and Top Shelf follow as they follow any read.
//
//  No look is taken while the app is not in front, while it asks who is watching, or while a
//  film, an episode or a channel is on screen. What was added meanwhile is fetched by the read
//  the app makes on the way back (on coming to the front, when a film closes), or found by the
//  first look after. A look that is on its way when a film starts reads nothing either: the
//  moment is asked again when the server has answered.
//
//  ponytail: what a read remembers is asked for beside its rows, not before them, and nothing
//  tells the look whether those rows came. So a title that lands between a row's answer and that
//  one, or a read whose rows fail after the server answered this, leaves the rows without a title
//  that counts as seen, until the server changes again or the rows are next read. The look's own
//  read has neither: what it found is from before its rows were asked for. If a title is ever
//  seen to be missed, ask before the rows and keep the answer only once their read has ended
//  (`RemediaServerReads.ended`: `ServerDataStore.$homeRows` sends only rows that changed).
//

import UIKit

@MainActor
final class RemediaNewTitlesLook {
    static let shared: RemediaNewTitlesLook = {
        let look = RemediaNewTitlesLook()
        look.tell = { RemediaNewTitleCards.shared.heard($0, from: $1) }
        look.forgot = { RemediaNewTitleCards.shared.forget() }
        look.rowsFailed = { ServerDataStore.shared.remediaFailure != nil }
        return look
    }()

    /// What a look came to.
    enum Found: Equatable {
        /// Not the moment for one, no Jellyfin server to ask, or the clock that would take it was
        /// stopped: nothing was asked.
        case notTaken
        /// The server did not answer.
        case failed
        /// The server answered and the answer was let go: while it was asked a film started, or
        /// the sign-in changed, and the answer is the user before's.
        case dropped
        /// As the rows are read: what the server holds is remembered.
        case remembered
        /// Nothing new.
        case same
        /// The newest title or the count is no longer what was remembered: the rows are read again.
        case changed
        /// Nothing was remembered, or the rows' last read failed, so nothing says the rows hold
        /// what the server holds: they are read again.
        case caughtUp
    }

    /// How long between two looks.
    var every = RemediaNewTitles.every
    /// A test run asks a server nothing of its own accord: there a look is taken only where a
    /// test takes it. `REMEDIA_PROFILES=on` at the start of a walk in a simulator turns it on.
    var startsByItself = !RemediaProfiles.isTestRun
    /// The Jellyfin server that is signed in. Each sign-in is a provider of its own, so two
    /// users of one server are told apart by it.
    var server: () -> JellyfinProvider? = { MediaProviderRegistry.shared.secondaryProviders.lazy.compactMap { $0 as? JellyfinProvider }.first }
    /// Reads the servers' rows again: Home and Top Shelf follow.
    var readAgain: () -> Void = { ServerDataStore.shared.reload() }
    /// Whether the rows' last read failed, in whole or in part (`RemediaServerReads`). The app's own
    /// look asks the app's own store, where `shared` is made; a look of a test's own has no such rows.
    var rowsFailed: () -> Bool = { false }
    /// Whether this is a moment for a look.
    var mayLook: () -> Bool = {
        RemediaNewTitlesLook.mayLook(inFront: UIApplication.shared.applicationState == .active,
                                     asking: RemediaProfileGate.shared.isUp,
                                     playing: RemediaNewTitlesLook.playerIsUp(over: RemediaNewTitlesLook.appsPage()))
    }
    /// The log's line. Counts only: a look names no title.
    static var note: (String) -> Void = { DiagLog.notice(.servers, $0) }
    /// Told what the server holds each time the server has said so and the answer is kept: as
    /// the rows are read, and at each look. The app's own look tells the cards in the corner
    /// (`RemediaNewTitleCards`), which read each library's newest titles when it has changed.
    var tell: (String, JellyfinProvider) -> Void = { _, _ in }
    /// Told when what was remembered is dropped: once nobody is signed in, and at a switch of
    /// profile. The app's own look tells the cards, which then know nothing either.
    var forgot: () -> Void = {}

    /// What the server held when it was last remembered, and whose sign-in was told so.
    private var known: String?
    private weak var asked: JellyfinProvider?
    /// Looks the server answered since something was last remembered, for the log.
    private var looks = 0
    private var saidNoAnswer = false
    /// The rows are being read because a look asked.
    private var asking = false
    private var clock: Task<Void, Never>?

    var isFollowing: Bool { clock != nil }

    /// Called each time the servers' rows are read (`RemediaLinks.serversChanged`). With a
    /// Jellyfin server signed in, what the server holds is remembered now and a look is taken
    /// each `every` after: the minute starts anew. Otherwise there is no look.
    func follow(signedIn: Bool) {
        // The look's own read: what it found, before these rows were asked for, stands.
        guard !asking else { return }
        clock?.cancel()
        clock = nil
        guard signedIn, startsByItself, server() != nil else {
            if !signedIn { forget() }
            return
        }
        clock = Task { [weak self] in
            await self?.remember()
            while let every = self?.every, (try? await Task.sleep(for: every)) != nil { await self?.look() }
        }
    }

    /// Drops what is remembered: when nobody is signed in, and at a switch of profile
    /// (`RemediaProfileGate.emptyWhatTheUserLeft`).
    func forget() {
        (known, asked, looks) = (nil, nil, 0)
        forgot()
    }

    /// As the rows are read: what the server holds now. One request, and nothing is read for
    /// it. Taken whatever is on screen: the rows are being read at this moment anyway. A server
    /// that does not answer leaves what was remembered: its rows did not come either.
    @discardableResult
    func remember() async -> Found {
        guard let server = server() else { return .notTaken }
        guard let found = await stamp(of: server) else { return .failed }
        guard server === self.server() else { return .dropped }
        (known, asked, looks) = (found, server, 0)
        tell(found, server)
        return .remembered
    }

    /// One look. The rows are read again when the server answered, this is still a moment for
    /// it, the answer is still this sign-in's, and it is not what was remembered.
    @discardableResult
    func look() async -> Found {
        // A clock that was stopped takes no look: its sleep can end in the moment it is let go.
        guard !Task.isCancelled, mayLook(), let server = server() else { return .notTaken }
        guard let found = await stamp(of: server) else { return .failed }
        // The answer can take a while. A film started meanwhile has the screen, and another
        // user may have entered: nothing is kept of it, so the first look after finds what is new.
        guard mayLook(), server === self.server() else { return .dropped }
        tell(found, server)
        looks += 1
        let before = asked === server ? known : nil
        // The rows' last read failed, and the server answers now: Home is mended with no press,
        // though the server's newest title is the one remembered.
        let mends = found == before && rowsFailed()
        guard found != before || mends else { return .same }
        Self.note(mends ? "New titles: the rows' last read failed and the server answers; the rows are read again"
                  : before == nil ? "New titles: nothing was remembered of the server's newest title; the rows are read again"
                                  : "New titles: the server's newest title or its count changed, at look \(looks); the rows are read again")
        (known, asked, looks) = (found, server, 0)
        asking = true
        readAgain()
        asking = false
        return before == nil || mends ? .caughtUp : .changed
    }

    private func stamp(of server: JellyfinProvider) async -> String? {
        do {
            let found = try await server.remediaNewestStamp()
            saidNoAnswer = false
            return found
        } catch {
            // A read that began meanwhile has asked again: this one was let go.
            guard !Task.isCancelled else { return nil }
            // Said once, not each minute: a server that is away for an hour is one line.
            if !saidNoAnswer { Self.note("New titles: the server did not answer the look: \(DiagLog.describe(error))") }
            saidNoAnswer = true
            return nil
        }
    }

    /// In front, with nobody being asked who is watching and nothing playing.
    static func mayLook(inFront: Bool, asking: Bool, playing: Bool) -> Bool {
        inFront && !asking && !playing
    }

    /// Whether a film, an episode, a channel or multiview is on screen: the page on top of
    /// `root`'s is a player, or stands over one. The players are the ones a held Play/Pause
    /// leaves alone, so a new player is named once, there.
    static func playerIsUp(over root: UIViewController?) -> Bool {
        var top = root
        while let over = top?.presentedViewController { top = over }
        var reached: UIResponder? = top
        while let here = reached {
            if RemediaProfileHold.players.contains(where: { here.isKind(of: $0) }) { return true }
            reached = here.next
        }
        return false
    }

    /// The root page of the app's own window. Who's Watching and the launch film are windows
    /// above it.
    static func appsPage() -> UIViewController? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .first { $0.windowLevel == .normal }?.rootViewController
    }
}
