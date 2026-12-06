// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPairingSession.swift
//  Remedia
//
//  The Apple TV's side of setting up from a phone, as one object the screens follow: open a code,
//  look for what a phone sent to it, ask before connecting, sign in, decline. What it keeps is one
//  Keychain item on this device only, deleted once somebody is signed in or a day has passed
//  since the service first said yes. A code that still waits when somebody signs in is closed at
//  the service as it is deleted. No server is asked anything before Connect.
//
//  A setup can also name a Seerr and a Live TV source. Connect signs in to Jellyfin first; only
//  with somebody signed in are the two tried, once each, and neither takes the sign-in back. Seerr
//  is connected with that sign-in, as Settings' Seerr page connects it: it is handed an address and
//  nothing else. What could not be added is handed to the screens once, to say.
//

import Foundation

@MainActor
final class RemediaPairingSession {
    /// The one item pairing keeps, in the Keychain, on this device only.
    nonisolated struct Kept: Codable, Equatable {
        var code: RemediaPairing.Code?          // the code that waits; nil once the service no longer knows it
        var count = 0                           // how many packages it has seen
        var setup: RemediaPairing.Setup?        // what arrived, opened
        var tried = false                       // the setup's sign-in was tried and failed
        var opened: Date                        // this Apple TV's clock when the service first said yes
        var deadline: Date                      // by this Apple TV's clock
    }

    @MainActor
    struct Store {
        var load: () -> Kept?
        var save: (Kept?) -> Bool               // nil deletes; false: it could not be kept

        private static let key = "remediaPairing"

        static let keychain = Store(
            load: {
                guard let text = KeychainHelper.get(key) else { return nil }
                guard let kept = try? JSONDecoder().decode(Kept.self, from: Data(text.utf8)) else {
                    // An item that is no Kept is deleted and read as nothing.
                    KeychainHelper.delete(key)
                    return nil
                }
                return kept
            },
            save: { kept in
                guard let kept else {
                    let deleted = KeychainHelper.delete(key)
                    if deleted { RemediaPairingSession.keptNothing = true }
                    return deleted
                }
                guard let data = try? JSONEncoder().encode(kept) else { return false }
                KeychainHelper.delete(key)
                RemediaPairingSession.keptNothing = false
                return KeychainHelper.add(data, account: key, in: KeychainHelper.service, thisDeviceOnly: true)
            })
    }

    nonisolated enum Standing: Equatable { case nothing, waiting, ready }   // for the first screen's card
    typealias Part = RemediaPairing.Part                                    // what a setup can name beside Jellyfin
    nonisolated enum Note: Equatable { case unreadable, failed(String) }

    nonisolated struct Shown: Equatable {
        let link: String
        let number: String
        let deadline: Date
        var looking: Bool                       // false: it stopped; Look Again
        var retry: Bool                         // a setup whose sign-in failed can be tried again
        var note: Note?
    }

    nonisolated enum State: Equatable {
        case idle, opening, unavailable
        case code(Shown)
        case gone(retry: Bool, note: Note?)     // the code is no longer good
        case question(RemediaPairing.Setup)
        case connecting, connected, declined
    }

    private(set) var state: State = .idle {
        didSet { if state != oldValue { onChange?(state) } }
    }
    var onChange: ((State) -> Void)?
    /// One line of the log. A line holds counts and an error's domain and code, never a field of a package.
    var note: (String) -> Void = { DiagLog.notice(.auth, $0) }

    private let service: RemediaPairingService
    private let store: Store
    private let signIn: (URL, String, String) async throws -> Void
    private let connectSeerr: (URL) async throws -> Void
    private let addLiveTV: (RemediaPairing.Setup.LiveTV) async throws -> Void
    private let signedIn: @MainActor () -> Bool
    private let now: () -> Date
    private let sleep: (TimeInterval) async throws -> Void

    /// A pair whose open was not answered with a yes, kept in memory only for `openAgain`.
    private var pending: RemediaPairing.Code?
    private var opener: Task<Void, Never>?
    private var looker: Task<Void, Never>?
    private var inFront = false
    private var signingIn = false
    private var ranOutNoted = false
    /// What the last sign-in that failed said; it goes with the tried setup while the app runs.
    private var failedNote: Note?
    /// What the setup that connected named and the Apple TV could not add, until a screen takes it.
    private var missed: [Part] = []
    private var lookStarted = Date.distantPast
    private var failures = 0

    init(service: RemediaPairingService = .live, store: Store = .keychain,
         signIn: @escaping (URL, String, String) async throws -> Void = { _ = try await JellyfinSession.signIn(serverURL: $0, username: $1, password: $2) },
         connectSeerr: @escaping (URL) async throws -> Void = { _ = try await RemediaSeerr.connect(typed: $0.absoluteString) },
         addLiveTV: @escaping (RemediaPairing.Setup.LiveTV) async throws -> Void = {
             // The check and add of the Apple TV's own Dispatcharr form, which tries an Xtream Codes login where it has to.
             try await LiveTVSourceConnector().connect(RemediaPairingSession.liveTVRequest(for: $0), name: "")
         },
         signedIn: @escaping @MainActor () -> Bool = { JellyfinSession.account != nil },
         now: @escaping () -> Date = Date.init,
         sleep: @escaping (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.service = service
        self.store = store
        self.signIn = signIn
        self.connectSeerr = connectSeerr
        self.addLiveTV = addLiveTV
        self.signedIn = signedIn
        self.now = now
        self.sleep = sleep
    }

    /// What the Apple TV's own Dispatcharr form would ask for a Live TV source a setup names: its
    /// address with its own user name and password, and nothing of the Jellyfin sign-in.
    static func liveTVRequest(for source: RemediaPairing.Setup.LiveTV) throws -> LiveTVSourceConnector.ServerRequest {
        try LiveTVSourceConnector().serverRequest(address: source.url.absoluteString, username: source.username,
                                                  password: source.password, channelProfile: "")
    }

    isolated deinit {
        opener?.cancel()
        looker?.cancel()
    }

    var standing: Standing {
        tidy()
        guard let kept = store.load() else { return .nothing }
        return kept.setup != nil && !triedHere(kept) ? .ready : .waiting
    }

    // MARK: what the screens call

    /// The code's screen is in front.
    func appear() {
        inFront = true
        guard !signingIn, state != .opening else { return }
        tidy()
        guard var kept = store.load() else { return open(RemediaPairing.Code()) }
        if let setup = kept.setup, !triedHere(kept) {
            if kept.tried {
                kept.tried = false
                _ = store.save(kept)
            }
            teach(setup)
            stopLooking()
            state = .question(setup)
        } else if kept.code != nil {
            show(kept, note: kept.tried ? failedNote : nil)
            startLooking()
        } else {
            state = .gone(retry: true, note: failedNote)
        }
    }

    /// It is not: looking stops, everything is kept.
    func leave() {
        inFront = false
        stopLooking()
    }

    func lookAgain() {
        tidy()
        guard store.load() != nil else { return end() }
        guard case .code = state else { return }
        startLooking()
    }

    /// From unavailable: ask the service again, with the same pair.
    func openAgain() {
        guard state == .unavailable else { return }
        open(pending ?? RemediaPairing.Code())
    }

    /// Closes this code, deletes what is kept, opens another.
    func newCode() {
        guard !signingIn else { return }
        opener?.cancel()
        stopLooking()
        dropEverything()
        pending = nil
        state = .idle
        appear()
    }

    func connect() {
        guard case .question(let setup) = state, let setup = usable(setup, tried: false) else { return }
        begin(setup)
    }

    /// A setup whose sign-in failed, once more, without the question.
    func connectAgain() {
        guard let setup = usable(nil, tried: true) else { return }
        begin(setup)
    }

    /// What the last Connect signed in without, handed over once.
    func takeMissed() -> [Part] {
        defer { missed = [] }
        return missed
    }

    /// Don't Connect.
    func decline() {
        guard !signingIn else { return }
        stopLooking()
        dropEverything()
        note("Pairing: declined")
        state = .declined
    }

    /// Menu on the question: everything is kept.
    func setAside() {
        stopLooking()
        state = .idle
    }

    /// The first screen: one look, when a code waits and the code's screen is not in front.
    /// The state is left as it is: the next `appear` reads what is kept.
    func peek() async {
        tidy()
        guard !inFront, !signingIn, let kept = store.load(), let code = kept.code else { return }
        let taken: RemediaPairingService.Taken
        do {
            taken = try await service.take(code, have: kept.count)
        } catch RemediaPairingService.Failure.gone {
            guard !inFront, !signingIn, var current = store.load(), current.code == code else { return }
            drop(code: &current)
            note("Pairing: the code ran out")
            return
        } catch {
            return
        }
        guard !inFront, !signingIn, var current = store.load(), current.code == code,
              let package = taken.package else { return }
        guard taken.count == 1, let setup = opened(package, with: code) else {
            refuse(count: taken.count, in: &current)
            return
        }
        current.count = taken.count
        arrived(setup, in: &current)
    }

    // MARK: what is kept

    /// Whether setting up from a phone is offered here: the switch, or a walk's own service. A test replaces it.
    static var isOffered: () -> Bool = { RemediaScope.pairing || RemediaPairing.walkSite != nil }
    /// The service a code is closed at when no session holds it. A test hands it its own.
    static var liveService: () -> RemediaPairingService = { .live }

    /// Deletes what pairing kept once somebody is signed in, or once its deadline has passed.
    /// Cheap to call often: after it found nothing it reads the Keychain again only once something was saved there.
    static func tidy(signedIn: Bool, now: Date = Date()) {
        guard !keptNothing else { return }
        guard let kept = Store.keychain.load() else { keptNothing = true; return }
        if signedIn { forget(now: now) } else if now >= kept.deadline { _ = Store.keychain.save(nil) }
    }

    /// Somebody is signed in: closes the code that still waits at the service, without waiting for it, and
    /// deletes the Keychain's item. A code whose deadline has passed is not closed: the service no longer
    /// knows it. Where setting up from a phone is not offered the item is deleted and nothing is asked.
    static func forget(now: Date = Date()) {
        if isOffered(), let kept = Store.keychain.load(), now < kept.deadline, let code = kept.code {
            close(code, at: liveService())
        }
        _ = Store.keychain.save(nil)
    }

    /// True once the Keychain was found to hold nothing, until something is saved there.
    fileprivate static var keptNothing = false

    /// Deletes what is kept when somebody is signed in or its deadline has passed. True when it deleted.
    @discardableResult
    private func tidy() -> Bool {
        guard let kept = store.load() else { return false }
        if signedIn() {
            dropEverything()
            return true
        }
        guard now() >= kept.deadline else { return false }
        _ = store.save(nil)
        if !ranOutNoted {
            ranOutNoted = true
            note("Pairing: the code ran out")
        }
        return true
    }

    /// Where pairing ends once nothing is kept, or it was deleted: looking stops.
    private func end() {
        stopLooking()
        state = signedIn() ? .connected : .gone(retry: false, note: nil)
    }

    /// The setup to sign in with, read from what is kept, never from the screen: nil when there is none to try,
    /// after ending pairing when somebody is signed in or nothing is kept.
    private func usable(_ asked: RemediaPairing.Setup?, tried: Bool) -> RemediaPairing.Setup? {
        guard !signingIn else { return nil }
        tidy()
        guard !signedIn(), let kept = store.load() else { end(); return nil }
        guard let setup = kept.setup, kept.tried == tried, asked == nil || asked == setup else { return nil }
        return setup
    }

    /// Closes the kept code at the service, without waiting for it, and deletes what is kept.
    /// A code whose deadline has passed is not closed: the service no longer knows it.
    private func dropEverything() {
        if let kept = store.load(), now() < kept.deadline, let code = kept.code { close(code) }
        _ = store.save(nil)
        failedNote = nil
    }

    private func close(_ code: RemediaPairing.Code) {
        Self.close(code, at: service)
    }

    private static func close(_ code: RemediaPairing.Code, at service: RemediaPairingService) {
        Task { try? await service.close(code) }
    }

    /// The service no longer knows the code: it goes from what is kept, and the whole item with it when no setup is kept.
    private func drop(code: inout Kept) {
        code.code = nil
        code.count = 0
        _ = store.save(code.setup == nil ? nil : code)
    }

    /// A setup whose sign-in failed in this run: one tried in an earlier run has no word of why it failed here,
    /// and is asked about again, so the screen never offers Try Again for a server it does not name.
    private func triedHere(_ kept: Kept) -> Bool {
        kept.tried && failedNote != nil
    }

    private func teach(_ setup: RemediaPairing.Setup) {
        let secrets = [setup.password, setup.liveTV?.username ?? "", setup.liveTV?.password ?? ""].filter { !$0.isEmpty }
        if !secrets.isEmpty { RemediaLogSecrets.shared.learn(secrets) }
    }

    private func opened(_ package: Data, with code: RemediaPairing.Code) -> RemediaPairing.Setup? {
        (try? RemediaPairing.unlock(package, with: code)).flatMap(RemediaPairing.setup(from:))
    }

    private func arrived(_ setup: RemediaPairing.Setup, in kept: inout Kept) {
        teach(setup)
        kept.setup = setup
        kept.tried = false
        failedNote = nil
        _ = store.save(kept)
        note("Pairing: a setup arrived and was read")
        for part in setup.unread ?? [] {
            note(part == .seerr ? "Pairing: the Seerr address that arrived could not be read"
                                : "Pairing: the Live TV source that arrived could not be read")
        }
    }

    // MARK: the code

    private func open(_ code: RemediaPairing.Code) {
        pending = code
        state = .opening
        let service = service
        opener = Task { [weak self] in
            do {
                let times = try await service.open(code)
                guard !Task.isCancelled, let self, state == .opening else { return }
                pending = nil
                let opened = now()
                guard let deadline = RemediaPairing.deadline(opened: opened, answered: opened, now: times.now, expires: times.expires),
                      store.save(Kept(code: code, opened: opened, deadline: deadline)) else {
                    close(code)
                    state = .unavailable
                    return
                }
                note("Pairing: a code was shown")
                show(Kept(code: code, opened: opened, deadline: deadline), note: nil)
                startLooking()
            } catch {
                guard !Task.isCancelled, let self, state == .opening else { return }
                switch error {
                case RemediaPairingService.Failure.taken:
                    pending = nil
                case RemediaPairingService.Failure.unavailable(let text):
                    note("Pairing: the service did not answer: \(text)")
                default:
                    let e = error as NSError
                    note("Pairing: the service did not answer: \(e.domain) \(e.code)")
                }
                state = .unavailable
            }
        }
    }

    private func show(_ kept: Kept, note: Note?) {
        guard let code = kept.code else { return }
        state = .code(Shown(link: code.link(at: service.site), number: code.number, deadline: kept.deadline,
                            looking: looker != nil, retry: kept.setup != nil && kept.tried, note: note))
    }

    private func setLooking(_ looking: Bool) {
        guard case .code(var shown) = state else { return }
        shown.looking = looking
        state = .code(shown)
    }

    // MARK: looking

    private func startLooking() {
        stopLooking()
        guard inFront, store.load()?.code != nil else { return }
        lookStarted = now()
        failures = 0
        let sleep = sleep
        looker = Task { [weak self] in
            while true {
                guard let wait = self?.nextWait() else { return }
                do { try await sleep(wait) } catch { return }
                guard !Task.isCancelled, let self, await look() else { return }
            }
        }
        setLooking(true)
    }

    private func stopLooking() {
        looker?.cancel()
        looker = nil
    }

    /// How long to wait before the next look, or nil: looking stopped, and the screen says so.
    private func nextWait() -> TimeInterval? {
        guard let wait = RemediaPairing.wait(elapsed: now().timeIntervalSince(lookStarted), failures: failures) else {
            looker = nil
            setLooking(false)
            return nil
        }
        return wait
    }

    /// One look. False: looking ends here.
    private func look() async -> Bool {
        tidy()
        guard let kept = store.load() else { end(); return false }
        guard let code = kept.code else {
            looker = nil
            setLooking(false)
            return false
        }
        let taken: RemediaPairingService.Taken
        do {
            taken = try await service.take(code, have: kept.count)
        } catch {
            guard !Task.isCancelled else { return false }
            guard var current = store.load() else { end(); return false }
            guard current.code == code else { return false }
            switch error {
            case RemediaPairingService.Failure.gone:
                drop(code: &current)
                note("Pairing: the code ran out")
                looker = nil
                state = .gone(retry: current.setup != nil, note: current.setup != nil ? failedNote : nil)
                return false
            case RemediaPairingService.Failure.unavailable(let text):
                note("Pairing: the service did not answer: \(text)")
            default:
                let e = error as NSError
                note("Pairing: the service did not answer: \(e.domain) \(e.code)")
            }
            failures += 1
            return true
        }
        guard !Task.isCancelled else { return false }
        guard var current = store.load() else { end(); return false }
        guard current.code == code else { return false }
        failures = 0
        // Never past a day from the first yes; a service that says it is over has the next look delete it.
        current.deadline = RemediaPairing.deadline(opened: current.opened, answered: now(),
                                                   now: taken.times.now, expires: taken.times.expires) ?? now()
        guard let package = taken.package else {
            _ = store.save(current)
            return true
        }
        if taken.count == 1, let setup = opened(package, with: code) {
            current.count = taken.count
            arrived(setup, in: &current)
            looker = nil
            state = .question(setup)
            return false
        }
        refuse(count: taken.count, in: &current)
        looker = nil
        state = .gone(retry: current.setup != nil, note: .unreadable)
        return false
    }

    /// The service keeps the first package a code is sent, so one that cannot be read leaves the code no use,
    /// and a code sent to more than once was sent to by somebody else with the link: nothing of it is used.
    /// The code is closed and dropped, and a new code is the way on.
    private func refuse(count: Int, in kept: inout Kept) {
        guard let code = kept.code else { return }
        note(count > 1 ? "Pairing: more than one setup was sent to the code, so none is used"
                       : "Pairing: what arrived could not be read")
        close(code)
        drop(code: &kept)
    }

    // MARK: the sign-in

    /// Signs in with a setup `usable` read from what is kept.
    private func begin(_ setup: RemediaPairing.Setup) {
        // A setup kept by an earlier run was never heard by this run's scrubber.
        teach(setup)
        signingIn = true
        stopLooking()
        state = .connecting
        Task { [weak self] in
            guard let self else { return }
            do {
                try await signIn(setup.url, setup.username, setup.password)
                // Somebody is signed in. What else the setup names is tried now, once each and side by side, from
                // what this run holds: the app's own sign-in has deleted what was kept. Neither takes the sign-in back.
                let seerr = Task { await self.tried(.seerr, setup.seerr, self.connectSeerr) }
                let liveTV = Task { await self.tried(.liveTV, setup.liveTV, self.addLiveTV) }
                let failed = [await seerr.value, await liveTV.value]
                // A part that could not be read was never tried: it was not added either.
                missed = [Part.seerr, .liveTV].filter { failed.contains($0) || setup.unread?.contains($0) == true }
                signingIn = false
                // The app's own sign-in has closed the code and deleted what was kept by now: only what is
                // still kept is closed here, so the service is asked once.
                dropEverything()
                note("Pairing: connected")
                state = .connected
            } catch {
                signingIn = false
                let e = error as NSError
                note("Pairing: the sign-in failed: \(e.domain) \(e.code)")
                failedNote = .failed(JellyfinSession.failureMessage(for: error))
                guard var kept = store.load() else {
                    state = .gone(retry: false, note: nil)
                    return
                }
                kept.setup = setup
                kept.tried = true
                _ = store.save(kept)
                if kept.code != nil {
                    show(kept, note: failedNote)
                    startLooking()
                } else {
                    state = .gone(retry: true, note: failedNote)
                }
            }
        }
    }

    /// One more part of a setup, where the setup names it: the part when it could not be added, nil otherwise.
    private func tried<Value: Sendable>(_ part: Part, _ value: Value?, _ add: (Value) async throws -> Void) async -> Part? {
        guard let value else { return nil }
        do {
            try await add(value)
            note(part == .seerr ? "Pairing: Seerr was connected" : "Pairing: the Live TV source was added")
            return nil
        } catch {
            let e = error as NSError
            note((part == .seerr ? "Pairing: Seerr was not connected" : "Pairing: the Live TV source was not added") + ": \(e.domain) \(e.code)")
            return part
        }
    }
}
