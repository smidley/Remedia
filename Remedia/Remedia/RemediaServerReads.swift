// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaServerReads.swift
//  Remedia
//
//  When every server's libraries and Home rows are read again, and what became of the last read.
//
//  Before, the app read them (`ServerDataStore.reload`: about eight requests to a Jellyfin server)
//  at each return to the app and at each watch-state change, whatever was read a moment before. A
//  film played to its end asked for all of it four times, and a launch twice. And a read that
//  failed was logged and dropped, so with nothing loaded Home said the library is empty.
//
//  - Behind a film nothing is read. The player says a title is watched while it is still up (at
//    its credits, and again at the stream's end), when Home is not on screen. The change waits,
//    and the player's last word, which it says once its stop has reached the server, reads once.
//    Leaving the app with a change waiting reads at once: Top Shelf is seen from outside. The
//    change waits until a read has ended well: tvOS can suspend the app before that read is
//    answered, and the app back in front then reads.
//  - The app back in front carries no news of its own. Its read is for nothing while one began a
//    moment ago (the launch's own) or every server's rows were read well within the last minute.
//    A watch-state change, a sign-in, a switch of profile and a new title on the server
//    (`RemediaNewTitlesLook`) each still read at once.
//  - What became of each server's last read is kept, so Home can say that a server could not be
//    reached (`HomeViewController.updateHomeState`). A read stands only when every request
//    of it was answered. One that failed, in whole or in part, stands for nothing: the app back
//    in front reads again, and so does the minute's look once the server answers it.
//
//  The root view's launch set-up is the third reader with no news: SwiftUI runs it again each
//  time the root view comes back from under a full-screen page, which is each time a player
//  closes. `launches()` lets it run once.
//

import UIKit

@MainActor
final class RemediaServerReads {
    /// A read that began less than this ago is the one a return to the app would ask for: at
    /// launch the scene turns active about half a second after the launch's own read began.
    static let just: TimeInterval = 5
    /// How long a read stands for a return to the app.
    static let fresh: TimeInterval = 60

    /// The clock, which a test moves.
    var now: () -> Date = Date.init
    /// Whether a player has the screen. A film that went without saying so holds nothing: the
    /// player's own word that it started is believed only while one is on screen.
    var playerUp: () -> Bool = { RemediaNewTitlesLook.playerIsUp(over: RemediaNewTitlesLook.appsPage()) }

    /// When the last read began.
    private(set) var began: Date?
    /// A watch-state change that came behind a film and has not been read for. It waits until a
    /// read has ended well.
    private(set) var owed = false
    private var playing = false
    private var outcomes: [String: Outcome] = [:]
    private var observers: [NSObjectProtocol] = []

    private enum Outcome {
        case read(Date)
        case failed(String)
    }

    // MARK: - The root view's launch set-up

    private static var launched = false

    /// Whether the root view's launch set-up should run: the first time it asks in a run of the
    /// app. Its later runs made every provider anew, so answers on their way were dropped as
    /// another sign-in's, and read every server's rows again over the read a player's close asks for.
    static func launches() -> Bool {
        defer { launched = true }
        return !launched
    }

    // MARK: - Behind a film

    /// Follows the player, and the app leaving the front, for `store`.
    func follow(_ store: ServerDataStore, center: NotificationCenter = .default) {
        observers.append(center.addObserver(forName: .playbackStarted, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.playing = true }
        })
        // The player says it stopped as it closes, before its stop has reached the server. Its
        // last watch-state change follows that, and is the one that reads.
        observers.append(center.addObserver(forName: .playbackStopped, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.playing = false }
        })
        observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self, weak store] _ in
            MainActor.assumeIsolated {
                // The change goes on waiting until this read has ended well (`read(_:)`).
                guard let self, self.owed else { return }
                store?.reload()
            }
        })
    }

    /// A watch-state change: whether it waits for the film to go. One that does not is read for now.
    func waits() -> Bool {
        if playing, !playerUp() { playing = false }
        owed = playing
        return playing
    }

    // MARK: - What became of a read

    func begins() { began = now() }

    /// A server's rows were read, every request of them answered. No watch-state change waits any longer.
    func read(_ providerID: String) {
        outcomes[providerID] = .read(now())
        owed = false
    }

    func failed(_ providerID: String, _ error: Error) {
        // A read that was let go for a newer one did not fail: the newer one says what the server did.
        guard !Task.isCancelled else { return }
        outcomes[providerID] = .failed(Self.words(for: error))
        // Nor is it a read to wait for: the app back in front a moment later reads again.
        began = nil
    }

    /// The end of a read whose list of libraries was answered. It was read well when each row's own
    /// request was answered too. Otherwise the rows that were there are kept, which is
    /// `ServerDataStore`'s own rule, and the read stands for nothing. `continuing` is nil when
    /// Continue Watching was not answered: its error was logged where it was caught, and reads here
    /// as a server out of reach.
    func ended(_ providerID: String, continuing: [MediaItem]?, recent: [(Int, Result<MediaHub?, Error>)]) {
        let unanswered = recent.lazy.compactMap { row -> Error? in
            if case .failure(let error) = row.1 { return error }
            return nil
        }.first ?? (continuing == nil ? MediaProviderError.unreachable : nil)
        if let unanswered { failed(providerID, unanswered) } else { read(providerID) }
    }

    /// A switch of profile: no read of the user before stands for the next one's.
    func forget() { (began, outcomes) = (nil, [:]) }

    /// Whether a read that carries no news would be for nothing: one began a moment ago and has not
    /// failed, or each of these servers was read well within the last minute.
    func isForNothing(_ providerIDs: [String]) -> Bool {
        let now = now()
        if let began, now.timeIntervalSince(began) < Self.just { return true }
        return !providerIDs.isEmpty && providerIDs.allSatisfy { id in
            if case .read(let at)? = outcomes[id] { return now.timeIntervalSince(at) < Self.fresh }
            return false
        }
    }

    /// What the first of these servers whose last read failed is to be said to have done.
    func failure(in providerIDs: [String]) -> String? {
        providerIDs.lazy.compactMap { id -> String? in
            if case .failed(let words)? = self.outcomes[id] { return words }
            return nil
        }.first
    }

    /// The error's own words where it has them ("Couldn't reach the server.", "The server didn't
    /// accept the sign-in."). Any other failure, such as a proxy's error page, reads as a server
    /// that could not be reached. No word is new.
    static func words(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? MediaProviderError.unreachable.localizedDescription
    }
}

extension ServerDataStore {
    /// A watch-state change (`.watchStateChanged`): read for now, unless a film has the screen.
    func remediaWatchStateChanged() {
        guard !remediaReads.waits() else { return }
        reload()
    }

    /// The app is in front again. The read a watch-state change is waiting for is made; any
    /// other is made unless it would be for nothing.
    func remediaReloadOnReturn() {
        guard remediaReads.owed || !remediaReads.isForNothing(sources.map(\.providerID)) else { return }
        reload()
    }

    /// What Home says when no row loaded and a server's last read failed, in whole or in part.
    var remediaFailure: String? { remediaReads.failure(in: sources.map(\.providerID)) }
}
