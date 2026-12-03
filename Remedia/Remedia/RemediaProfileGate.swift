// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfileGate.swift
//  Remedia
//
//  Who is watching: several users of the Jellyfin server can be saved, and a Who's Watching
//  screen comes up after the app is opened, unless one user is set to open with no question.
//  Here: when the app asks, and entering the profile picked.
//
//  The app holds one Jellyfin sign-in, and both users are users of one server, under one id. So
//  everything the app keeps by server and not by user is emptied before the sign-in changes: a
//  load keeps what was there when it fails, and a switch must show nothing of the user before
//  even when the server cannot be reached. `enter` is the one place that is done.
//
//  The screen (`RemediaWhoIsWatchingViewController`) is in a window of its own, over the app's
//  and under the launch film's, and that window is the key one while it is up: it covers the app
//  from its first frame, and the remote reaches nothing behind it, whatever is open there.
//  Behind it the app loads as whoever watched last.
//

import Observation
import UIKit

@MainActor
@Observable
final class RemediaProfileGate {
    static let shared = RemediaProfileGate()

    enum Outcome: Equatable {
        case entered
        /// The user's sign-in is dead: its password signs it in again.
        case dead
        /// The server knows the user and is not letting it in right now.
        case refused
    }

    enum Screen: Equatable {
        case none
        /// Who's Watching. It can be closed when the sidebar's top row or a held Play/Pause opened it.
        case asking(canClose: Bool)
        /// Somebody was picked, or the app is going to its start user: the screen stays, with
        /// that face marked, until the user's Home has loaded.
        case entering(String)
    }

    /// How long the app may be away before coming back asks who is watching.
    static let away: TimeInterval = 30

    private(set) var screen: Screen = .none
    /// Counts the changes to the saved users, so the sidebar's top row is drawn again.
    private(set) var roster = 0

    var isUp: Bool { screen != .none }

    /// Stops playback and dismisses whatever is presented over the shell.
    @ObservationIgnored var closesWhatIsOpen: () -> Void = {}
    /// Told once another user is the app's sign-in: the app starts again at Home.
    @ObservationIgnored var onEntered: () -> Void = {}
    /// How long the screen waits for the new user's Home, so no empty Home flashes by.
    @ObservationIgnored var hold: TimeInterval = 3
    /// Whether the user's Home can be shown: it has rows, from the servers or from the copy this
    /// Apple TV kept of them (`RemediaHomeKeep`), or the servers have loaded, or failed to.
    @ObservationIgnored var loaded: () -> Bool = { !ServerDataStore.shared.isLoading || !ServerDataStore.shared.homeRows.isEmpty }
    /// How long the server has to say whether a user may come in. A server that is slow, or not
    /// there, would otherwise hold a pick for the request's own half minute.
    @ObservationIgnored var patience: TimeInterval = 3
    /// Where the log's line of a switch goes: the app's log unless a test sets another. It names no user.
    @ObservationIgnored var note: (String) -> Void = { DiagLog.notice(.profile, $0) }
    /// The user the log was last told is held for want of an answer.
    @ObservationIgnored private var toldHeld: String?

    @ObservationIgnored private let givenLinks: DeepLinkHandler?
    @ObservationIgnored private var links: DeepLinkHandler { givenLinks ?? .shared }
    @ObservationIgnored private var leftAt: Date?
    @ObservationIgnored private weak var app: UIWindow?
    /// The screen's window, while it is up.
    @ObservationIgnored private(set) var window: UIWindow?
    /// Whether a PIN or a password has been asked on the screen since it came up. Each takes
    /// tvOS's one keyboard from what is under the screen (`gaveTheKeyboardBack`). Who's Watching
    /// sets it.
    @ObservationIgnored var tookTheKeyboard = false
    @ObservationIgnored private var watching: [NSObjectProtocol] = []
    /// The user just entered, whose face is carried into the closed sidebar as the screen goes.
    @ObservationIgnored private var carrying: String?

    /// `links` is the app's own handler unless a test passes another.
    init(links: DeepLinkHandler? = nil) {
        givenLinks = links
    }

    // MARK: - When the app asks

    /// Called once, as the app starts. With two users or more, or one with a PIN, the app asks who is watching, or
    /// goes to its start user, before anything is shown. Not in a test run: a run that left two
    /// users saved would cover every later test's pages.
    func arm(testRun: Bool = RemediaProfiles.isTestRun) {
        guard !testRun else { return }
        comeUp(closing: false)
        if self === Self.shared { follow() }
    }

    /// The sidebar's top row, and a held Play/Pause (`RemediaProfileHold`), with one user saved or
    /// more: a lone user enters through it too.
    @discardableResult
    func open() -> Bool {
        guard screen == .none, !RemediaProfiles.all.isEmpty else { return false }
        show(.asking(canClose: true))
        return true
    }

    /// Menu, on a screen the sidebar or a held Play/Pause opened. Nothing changes.
    func close() {
        guard screen == .asking(canClose: true) else { return }
        show(.none)
    }

    /// The app went to the background: the Home screen, another app, sleep.
    func left(now: Date = Date()) {
        if leftAt == nil { leftAt = now }
    }

    /// The app is back. After `away` it asks again, or goes back to its start user. What Who's
    /// Watching had open over it is closed first (a PIN screen, a menu, the picture selector): a
    /// selector opened with a profile's PIN typed would otherwise still be open, and still
    /// sending what is chosen to the Jellyfin server, for whoever comes back.
    func returned(now: Date = Date()) {
        guard let since = leftAt else { return }
        leftAt = nil
        guard now.timeIntervalSince(since) >= Self.away else { return }
        if let screen = window?.rootViewController, screen.presentedViewController != nil { screen.dismiss(animated: false) }
        comeUp(closing: true)
    }

    /// Whether picking that profile asks for its PIN first: wherever a profile is picked, but
    /// not again of whoever is watching when the sidebar or a held Play/Pause opened the screen.
    func needsPIN(_ userID: String) -> Bool {
        guard RemediaProfilePIN.has(userID) else { return false }
        return !(screen == .asking(canClose: true) && userID == JellyfinSession.account?.userID)
    }

    /// A face was chosen, and its PIN given where it has one. The screen stays, with that face
    /// marked, until the user's Home has loaded or failed. Where the user is not entered the
    /// screen asks again.
    @discardableResult
    func picked(_ userID: String) async -> Outcome {
        guard case .asking(let canClose) = screen else { return .refused }
        return await go(to: userID, orAsk: canClose, carries: true)
    }

    /// With two users or more, or one with a PIN: a lone user with no PIN opens straight in.
    static var asksAtAStart: Bool {
        let users = RemediaProfiles.all
        return users.count > 1 || users.first.map { RemediaProfilePIN.has($0.id) } == true
    }

    private func comeUp(closing: Bool) {
        guard Self.asksAtAStart else { return }
        if let start = RemediaProfiles.startUserID {
            // The app opens as its start user, with no question. Also over the sidebar's own
            // screen, left open when the app was left: Menu would close that one onto whoever
            // had been watching.
            guard screen == .none || screen == .asking(canClose: true), start != JellyfinSession.account?.userID else { return }
            if closing { closesWhatIsOpen() }
            show(.entering(start))
            Task { await go(to: start, orAsk: false) }
        } else {
            guard screen == .none || screen == .asking(canClose: true) else { return }
            if closing { closesWhatIsOpen() }
            show(.asking(canClose: false))
        }
    }

    /// `carries`: the face travels into the sidebar's picture, for a face the viewer picked that is
    /// not the one already watching (never for the start user the app opens as by itself).
    private func go(to userID: String, orAsk canClose: Bool, carries: Bool = false) async -> Outcome {
        let carries = carries && userID != JellyfinSession.account?.userID
        show(.entering(userID))
        let outcome = await enter(userID)
        guard outcome == .entered else {
            show(.asking(canClose: canClose))
            return outcome
        }
        let end = Date().addingTimeInterval(hold)
        while !loaded(), Date() < end { try? await Task.sleep(for: .milliseconds(50)) }
        carrying = carries ? userID : nil
        show(.none)
        carrying = nil
        return .entered
    }

    private func show(_ next: Screen) {
        guard next != screen else { return }
        let wasUp = isUp
        screen = next
        // A Top Shelf card or a link waits for a user (`RemediaLinks.serversChanged` leaves it waiting).
        if isUp, !wasUp { links.isShellReady = false }
        stage()
        // The app's window has the remote again before a link that waited opens over it.
        if !isUp, wasUp, JellyfinSession.account != nil { links.isShellReady = true }
    }

    // MARK: - The sidebar

    /// The sidebar's rows as Remedia shows them: the top row has the picture of whoever is
    /// watching and, with two users, opens Who's Watching, and a user with limits has no
    /// Settings row (`RemediaProfiles.hidesSettings`).
    static func sidebar(_ sections: [ShellSidebarSection]) -> [ShellSidebarSection] {
        _ = shared.roster   // drawn again when the saved users change
        let canSwitch = !RemediaProfiles.all.isEmpty, noSettings = RemediaProfiles.hidesSettings
        let picture = RemediaProfilePictures.watching
        guard canSwitch || noSettings || picture != nil else { return sections }
        return sections.compactMap { section in
            let items = section.items.filter { !(noSettings && $0.tab == .settings) }.map { item -> ShellSidebarItem in
                guard item.tab == .account else { return item }
                var row = item
                if canSwitch { row.canSwitchProfile = true }
                if let picture { row.avatarURL = picture }
                return row
            }
            return items.isEmpty ? nil : ShellSidebarSection(title: section.title, items: items)
        }
    }

    /// Says in the log that whoever is watching is held to limits because nothing is known of
    /// the user: the server has not answered, or its answer said nothing of limits. One line for
    /// a hold, however often the servers reload while it lasts, and no name.
    func noteWhetherHeld() {
        let held = RemediaProfiles.active.flatMap { $0.limits.isUnknown ? $0.id : nil }
        if let held, held != toldHeld { note("Profile limits: not known from the server, so the user is held to limits") }
        toldHeld = held
    }

    // MARK: - Entering a profile

    /// Makes `userID` the user who is watching. The server is asked about the user first, with
    /// the user's own token. Where the user is not entered, the app stays as it was.
    @discardableResult
    func enter(_ userID: String) async -> Outcome {
        let began = Date()
        // The request is not cancelled when `patience` runs out: an answer that lands later
        // still brings the user's limits up to date.
        let asking = Task { await RemediaProfiles.ask(userID) }, patience = patience
        let answer = await RemediaSeerrLists.first(asking, before: Task { try? await Task.sleep(for: .seconds(patience)) })
        var said = ""
        switch answer {
        case .dead?:
            note("Profile switch: not entered, the sign-in is dead")
            return .dead
        case .refused?:
            note("Profile switch: not entered, the server refuses the user for now")
            return .refused
        // No answer is not a refusal: the user is entered with its limits as last read, and
        // Home is what it is on any start with the server away.
        case .unreachable?: said = ", the server gave no answer"
        case nil: said = ", the server gave no answer in time"
        case .fine?: break
        }
        guard userID != JellyfinSession.account?.userID else { return .entered }
        closesWhatIsOpen()
        // Nothing waits between the emptying and the new sign-in, so no load of the user
        // before can put a row back in that moment.
        Self.emptyWhatTheUserLeft()
        do {
            try await RemediaProfiles.enter(userID)
        } catch {
            // No token for that user: the app is still the user before, whose rows come back.
            ServerDataStore.shared.reload()
            note("Profile switch: not entered, no sign-in is kept for the user")
            return .dead
        }
        // Live TV applies its rule for a user with limits when it is told the sign-in changed.
        LiveTVDataStore.shared.profileRestrictionsChanged()
        onEntered()
        // What a switch costs on an Apple TV is not known, so the log is told: a time, and no name.
        note("Profile switch: entered in " + String(format: "%.1f s", Date().timeIntervalSince(began)) + said)
        return .entered
    }

    /// Everything the app keeps by server and not by user.
    static func emptyWhatTheUserLeft() {
        // Libraries, Home's rows, Continue Watching, favourites rows, playlists.
        ServerDataStore.shared.remediaForget()
        // A copy of the user before's rows that is still being read is not drawn.
        ServerDataStore.shared.remediaKeep.stop()
        PersonalHomeRows.shared.remediaForget()
        PlaylistAvailability.shared.remediaForget()
        // The server's Live TV holds the old user's token, and is only added when none is there.
        JellyfinLiveTVProvider.sync(nil)
        // What Remedia's own pages keep: the Networks row, the Genres row and the listing of the
        // libraries it is made of, Home's holiday, the year, a network's page and a genre's, Discover, Collections.
        RemediaNetworkStore.shared.forget()
        RemediaGenreStore.shared.forget()
        RemediaSeasonStore.shared.forget()
        RemediaYearStore.shared.forget()
        RemediaLibraryListing.shared.forget()
        RemediaNetworkTitles.shared.forgetAll()
        RemediaDiscover.kept.forgetAll()
        RemediaDiscover.outcome = nil
        RemediaCollectionsStore.shared.forget()
        RemediaCollectionsLists.shared.forgetAll()
        // The Seerr session, and what Seerr's lists and a title's page kept under it.
        RemediaSeerr.putAway()
        // What the look for new titles remembered of the server: it is the user before's. The look
        // tells the cards in the corner, which drop what they knew and take any card off the screen.
        RemediaNewTitlesLook.shared.forget()
    }

    // MARK: - The screen's window

    private func when(_ name: Notification.Name, _ act: @escaping @MainActor (RemediaProfileGate, UIWindow?) -> Void) {
        watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
            // UIKit posts these on the main thread.
            let window = note.object as? UIWindow
            MainActor.assumeIsolated { if let self { act(self, window) } }
        })
    }

    /// What the app's own gate follows: the app's first window, which the screen goes up over;
    /// the app leaving and coming back; the saved users changing. Called by `arm`, and by a test
    /// of the real closing, before `cover`.
    func follow() {
        guard watching.isEmpty else { return }
        when(UIWindow.didBecomeVisibleNotification) { gate, window in
            // The app's own window: not this screen's, and not the launch film's, which is above every other.
            guard gate.app == nil, let window, !(window is Over), window.windowLevel == .normal else { return }
            gate.cover(window)
        }
        when(UIApplication.didEnterBackgroundNotification) { gate, _ in gate.left() }
        when(UIApplication.willEnterForegroundNotification) { gate, _ in gate.returned() }
        when(RemediaProfiles.changedNotification) { gate, _ in gate.rosterChanged() }
        closesWhatIsOpen = { [weak self] in
            MusicQueue.shared.stop()
            MusicQueue.shared.clear()
            self?.app?.rootViewController?.dismiss(animated: false)
        }
    }

    private func rosterChanged() {
        roster += 1
        // Nobody is left to ask about: a sign-out, or a sign-in from elsewhere that started the list again.
        if isUp, RemediaProfiles.all.isEmpty { show(.none) }
    }

    /// `app` is the window the screen goes up over: the app's first, or a test's. It is also the
    /// window a held Play/Pause is listened for on.
    func cover(_ app: UIWindow) {
        if self.app == nil { when(UIWindow.didBecomeKeyNotification) { gate, window in gate.keepTheRemote(from: window) } }
        self.app = app
        RemediaProfileHold.install(in: app, opening: self)
        stage()
    }

    /// Takes the screen's window down and lets go of the app's. For a test's gate.
    func uncover() {
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
        window?.isHidden = true
        window = nil
        app = nil
    }

    /// The screen's window follows `screen`: up, over the app's window and with the remote,
    /// while somebody is asked or entered, and down after.
    private func stage() {
        guard let app, let scene = app.windowScene else { return }
        if isUp {
            guard window == nil else { return }
            let over = Over(windowScene: scene)
            over.frame = app.frame
            // Over the app, under the launch film (`.alert + 1`).
            over.windowLevel = .normal + 1
            // The app behind has loaded as whoever watched last: VoiceOver reads none of it.
            over.accessibilityViewIsModal = true
            over.rootViewController = RemediaWhoIsWatchingViewController(gate: self)
            // The launch film takes the first press here too. The app's pages are asked about
            // Menu, and each declines for a window that is not its own.
            MenuPressInterceptor.install(in: over)
            tookTheKeyboard = false
            window = over
            over.makeKeyAndVisible()
            // Focus at once. Left to itself UIKit moves focus into a window that has just become
            // key only after its next commit, some milliseconds on. Meanwhile tvOS reports, in two
            // parts the main thread acts on one after the other, that the remote left the app's
            // window and that it reached this one. When the first is acted on alone while focus is
            // still on the page, UIKit drops focus, remembers the page's item, and at the second
            // gives focus back to that item, making the app's window key to do so. `keepTheRemote`
            // then takes key back with focus left on the page: the screen was up with no face in
            // focus and Select dead (once in eleven holds of Play/Pause, tvOS 27.2).
            // With focus here by then, a face is all UIKit can drop and give focus back to.
            UIFocusSystem.focusSystem(for: over)?.updateFocusIfNeeded()
        } else if let over = window {
            window = nil
            over.isUserInteractionEnabled = false
            app.makeKey()
            if tookTheKeyboard { NotificationCenter.default.post(name: Self.gaveTheKeyboardBack, object: app) }
            // The page fades, not the window: a face carried into the sidebar lies on the window.
            let page = over.rootViewController?.view
            if let carrying, let screen = over.rootViewController as? RemediaWhoIsWatchingViewController {
                RemediaProfileCarry.carry(screen.faces.first { $0.userID == carrying }?.picture, in: over)
            }
            RemediaMotion.animate(RemediaMotion.settle, { page?.alpha = 0 }, done: {
                over.isHidden = true
                over.rootViewController = nil
            })
        }
    }

    /// Whatever made the app's window the key one while the screen is up, the remote stays the
    /// screen's: SwiftUI makes the app's window key once it is on screen, after this one is. Any
    /// other window (the system's keyboard) keeps the remote it took.
    private func keepTheRemote(from other: UIWindow?) {
        guard let window, isUp, let other, other === app, !window.isKeyWindow else { return }
        window.makeKey()
    }

    /// Posted when the screen has given the remote back to the app's window, which is its object,
    /// after a PIN or a password was asked on it. tvOS has one keyboard, and that PIN or password
    /// took it from whatever under the screen had it: the Search page's keys
    /// (`RemediaSearchPages.keyboardBack`). A screen that asked neither took nothing, and nothing
    /// is posted.
    static let gaveTheKeyboardBack = Notification.Name("RemediaProfileGate.gaveTheKeyboardBack")

    /// The screen's window.
    private final class Over: UIWindow {}
}
