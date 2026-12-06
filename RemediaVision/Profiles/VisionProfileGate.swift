// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import Foundation

/// Who is watching, on Apple Vision Pro: when the window asks, and entering the profile picked.
/// The rules are the ones every app shares (`RemediaProfileRules`); this holds the screen's state
/// and gives a switch the window's own hooks.
@MainActor
final class VisionProfileGate: ObservableObject {
    enum Screen: Equatable {
        case none
        /// Who's Watching. It can be closed when the sidebar's picture opened it.
        case asking(canClose: Bool)
        /// Somebody was picked: the screen stays, with that face marked, until the switch is done.
        case entering(String)
    }

    typealias Outcome = RemediaProfileRules.Outcome
    typealias Rules = (_ userID: String, _ hooks: RemediaProfileHooks, _ closesWhatIsOpen: () -> Void,
                       _ onEntered: () -> Void) async -> Outcome

    @Published private(set) var screen: Screen = .none
    /// Counts the changes to the saved users, so faces and the sidebar are drawn again.
    @Published private(set) var roster = 0
    /// Counts the times the window came back after `RemediaProfileRules.away`. Whatever was open
    /// (a page, a sheet, a PIN or picture selector on Who's Watching) is torn down on each, so a
    /// sheet opened behind a typed PIN is not left for whoever comes back.
    @Published private(set) var resets = 0

    /// What is open over Who's Watching's faces: one at a time. Emptied when the window comes back
    /// after the time away.
    enum Over: Identifiable {
        /// A PIN, then the profile is entered.
        case pin(String)
        /// A PIN, then its picture can be changed and sent to the server.
        case pencilPIN(String)
        case picture(String, sends: Bool)
        /// A dead sign-in: the user's Jellyfin password makes a new one.
        case password(String)

        var id: String {
            switch self {
            case .pin(let user): "pin " + user
            case .pencilPIN(let user): "pencil " + user
            case .picture(let user, _): "picture " + user
            case .password(let user): "password " + user
            }
        }
    }

    @Published var over: Over?

    var isUp: Bool { screen != .none }

    /// Empties what the window keeps of the user before: the browse store's rows.
    var forgetBrowse: () -> Void = {}
    /// Reads the servers again.
    var reloadBrowse: () -> Void = {}
    /// Told once another user is the sign-in: the shell's stacks reset and the rows are read again.
    var sessionChanged: () -> Void = {}
    /// Stops playback and whatever plays beside it.
    var closesWhatIsOpen: () -> Void = {}
    /// Whether the app asks at a start, and the user it opens as. A test passes its own.
    var asksAtAStart: () -> Bool = { RemediaProfileRules.asksAtAStart() }
    var startUserID: () -> String? = { RemediaProfiles.startUserID }
    /// The shared switch. A test passes one that needs no server.
    var rules: Rules
    /// Set once the window has given the gate its hooks.
    var isFollowed = false

    private var leftAt: Date?
    private var watching: AnyCancellable?

    init(patience: TimeInterval = 3, rules: Rules? = nil) {
        self.rules = rules ?? { userID, hooks, closes, onEntered in
            await RemediaProfileRules.enter(userID, patience: patience, hooks: hooks, closesWhatIsOpen: closes,
                                            onEntered: onEntered, note: { DiagLog.notice(.profile, $0) })
        }
        watching = NotificationCenter.default.publisher(for: RemediaProfiles.changedNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rosterChanged() }
    }

    // MARK: - When the window asks

    /// Called once as the window first shows. Not in a test run: a run that left two users saved
    /// would cover every later test's window.
    func arm(testRun: Bool = RemediaProfiles.isTestRun) {
        guard !testRun else { return }
        comeUp(closing: false)
    }

    /// The sidebar's picture, with one user saved or more.
    @discardableResult
    func open() -> Bool {
        guard screen == .none, !RemediaProfiles.all.isEmpty else { return false }
        screen = .asking(canClose: true)
        return true
    }

    /// Close, on a screen the sidebar's picture opened. Nothing changes.
    func close() {
        guard screen == .asking(canClose: true) else { return }
        screen = .none
    }

    /// The window went to the background.
    func left(now: Date = Date()) {
        if leftAt == nil { leftAt = now }
    }

    /// The window is back: after `RemediaProfileRules.away` it asks again, or goes to its start user.
    func returned(now: Date = Date()) {
        guard let since = leftAt else { return }
        leftAt = nil
        guard now.timeIntervalSince(since) >= RemediaProfileRules.away else { return }
        comeUp(closing: true)
    }

    /// Whether picking that profile asks for its PIN: wherever a profile is picked, but not again
    /// of whoever is watching when the sidebar opened the screen.
    func needsPIN(_ userID: String, has: (String) -> Bool = { RemediaProfilePIN.has($0) }) -> Bool {
        guard has(userID) else { return false }
        return !(screen == .asking(canClose: true) && userID == JellyfinSession.account?.userID)
    }

    private func comeUp(closing: Bool) {
        guard asksAtAStart() else { return }
        // Also when the screen is already asking: what it had open over it goes.
        if closing {
            resets += 1
            over = nil
        }
        if case .entering = screen { return }
        if let start = startUserID() {
            guard start != JellyfinSession.account?.userID else { return }
            if closing { closesWhatIsOpen() }
            Task { await go(to: start, orAsk: false) }
        } else {
            if closing { closesWhatIsOpen() }
            screen = .asking(canClose: false)
        }
    }

    // MARK: - Entering a profile

    /// A face was chosen, and its PIN given where it has one. Where the user is not entered the
    /// screen asks again.
    @discardableResult
    func picked(_ userID: String) async -> Outcome {
        guard case .asking(let canClose) = screen else { return .refused }
        return await go(to: userID, orAsk: canClose)
    }

    private func go(to userID: String, orAsk canClose: Bool) async -> Outcome {
        screen = .entering(userID)
        let outcome = await enter(userID)
        screen = outcome == .entered ? .none : .asking(canClose: canClose)
        return outcome
    }

    /// Makes `userID` the user who is watching, with the window's hooks.
    @discardableResult
    func enter(_ userID: String) async -> Outcome {
        let forgetBrowse = forgetBrowse, reloadBrowse = reloadBrowse
        let hooks = RemediaProfileHooks(reload: reloadBrowse,
                                        forget: {
                                            RemediaProfileRules.forgetShared()
                                            // Which libraries have collections was the user before's answer.
                                            RemediaCollectionsStore.shared.forget()
                                            forgetBrowse()
                                        },
                                        stopKeep: {})
        return await rules(userID, hooks, closesWhatIsOpen, sessionChanged)
    }

    /// A PIN was set or taken off: faces and rows are drawn again.
    func touch() { roster += 1 }

    private func rosterChanged() {
        roster += 1
        // Nobody is left to ask about: a sign-out, or a sign-in from elsewhere that started the list again.
        if isUp, RemediaProfiles.all.isEmpty { screen = .none }
    }

    // MARK: - Following the sign-in

    /// The browse store has no server left: a sign-out, or a profile switch that empties the rows
    /// with the sign-in still there. With no sign-in left, nothing plays on.
    func serversLeft(signedIn: Bool, changed: (Bool) -> Void = { VisionProfileGate.serversChanged(signedIn: $0) }) {
        changed(signedIn)
        if !signedIn { closesWhatIsOpen() }
    }

    /// Called each time the servers are read, and at a sign-out: the saved users follow the
    /// sign-in, the limits of whoever is watching are read again, a picture that waited is sent,
    /// and a setup from a phone that waited is tidied.
    static func serversChanged(signedIn: Bool) {
        RemediaProfiles.noteActive()
        // A device that held a sign-in is not offered the sign-in iCloud holds after a new install.
        if JellyfinSession.account != nil { RemediaCloud.signedInHere.set() }
        RemediaPairingSession.tidy(signedIn: signedIn)
        RemediaSeerr.jellyfinChanged()
        guard signedIn else { return }
        Task {
            await RemediaProfiles.refreshActive()
            RemediaSeerr.limitsRead()
            for waiting in RemediaProfiles.all where waiting.unsentPicture != nil {
                await RemediaProfilePictures.send(for: waiting.id)
            }
        }
    }
}
