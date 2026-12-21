// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaUpNextWait.swift
//  Remedia
//
//  An Up Next that asks does not wait for good.
//
//  Up Next counts down to the next episode, and starts it. Where it counts nothing down, it asks
//  and waits for the remote: after a film of its collection, for a title to watch next, with the
//  countdown switched off or stopped, past the autoplay limit. Nothing ended that wait. Over a
//  title that had ended, the card stood on a black screen for as long as nothing was pressed.
//
//  So once the title is over and the card counts nothing down, the wait runs: `patience` with
//  nothing pressed, and the player closes, as Dismiss there closes it. It never starts the next
//  title: a film left running would play its whole collection through and mark each film
//  watched.
//
//  While the title still plays its credits the card is a glance: after `glance` with nothing
//  pressed it folds into its button, as Dismiss there folds it, and the credits play on. At the
//  title's end the card is back, and the wait above runs. A title paused in its credits keeps its
//  card: the glance begins again when it plays.
//
//  The "You May Also Like" card is no part of this: it counts down `alsoLikeCountdown` seconds and then
//  goes away for good (`UniversalPlayerViewModel.remediaSpendAlsoLike`).
//
//  A move between the card's buttons begins the wait again (`startOver`). A next title that is
//  being made ready is left alone: the wait begins again for as long as that hand-over runs.
//
//  Nothing is animated here, and the card shows no count: the player closes as it does on Dismiss.
//

import Combine
import Foundation

@MainActor
final class RemediaUpNextWait {
    /// How long an Up Next that asks stands over a title that is over, with nothing pressed. A
    /// `var`, so a test can shorten it.
    static var patience: Duration = .seconds(60)

    /// How long an Up Next that asks stands over credits that still play, with nothing pressed,
    /// before it folds into its button. A `var`, so a test can shorten it.
    static var glance: Duration = .seconds(15)

    /// How many seconds the "You May Also Like" card counts down before it goes away for good. A
    /// `var`, so a test can shorten it.
    static var alsoLikeCountdown = 30

    /// Whether a wait runs: the card is up and no countdown is running.
    static func runs(card: PostVideoState, counting: Bool) -> Bool {
        card == .showingEpisodeSummary && !counting
    }

    /// How long the card stands with nothing pressed: `patience` over a title that is over,
    /// `glance` while it still plays.
    static func length(over: Bool) -> Duration { over ? patience : glance }

    private weak var player: UniversalPlayerViewModel?
    private var watching: AnyCancellable?
    private var wait: Task<Void, Never>?
    /// Whether the wait that runs was begun over a title that was over.
    private var waitsOver = false

    /// Follows `player` from here on. The player keeps the wait, so the two go together.
    func follow(_ player: UniversalPlayerViewModel) {
        self.player = player
        // A published value is sent before it is set: the hop to the main queue reads the new one.
        watching = player.$postVideoState
            .combineLatest(player.$playbackState, player.$countdownSeconds, player.$isCountdownPaused)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.look() }
    }

    /// The remote was used on the card: the wait begins again.
    func startOver() {
        wait?.cancel()
        wait = nil
        look()
    }

    private func look() {
        guard let player, player.remediaUpNextWaits else {
            wait?.cancel()
            wait = nil
            return
        }
        // A title that ends under its card begins the longer wait: the glance was for its credits.
        let over = player.remediaIsOver
        if wait != nil, waitsOver != over { wait?.cancel(); wait = nil }
        guard wait == nil else { return }
        waitsOver = over
        wait = Task { [weak self] in
            repeat {
                try? await Task.sleep(for: Self.length(over: over))
                if Task.isCancelled { return }
            } while self?.player?.remediaIsHandingOver == true
            guard let self else { return }
            self.wait = nil
            guard let player = self.player, player.remediaUpNextWaits else { return }
            // The title ended as the glance did: its end has the longer wait.
            if player.remediaIsOver != over { self.look() } else { player.closePostVideo(byViewer: false) }
        }
    }

    isolated deinit { wait?.cancel() }
}

extension UniversalPlayerViewModel {
    /// A title is over once it has ended, or is paused within a second of its end (the measure
    /// Skip Credits uses): by its source the engine reports a title paused once a seek's target
    /// is within half a second of its end, and by its comments no end of playback follows a
    /// seek to the very end.
    var remediaIsOver: Bool {
        playbackState == .ended
            || (playbackState == .paused
                && MarkerSkipPolicy.outcome(isCredits: true, markerEnd: currentTime, duration: duration) == .finish)
    }

    /// Whether Up Next is waiting for the remote with nothing to end its wait.
    var remediaUpNextWaits: Bool {
        // The glance is for credits that play under a card with a button to fold into: a title
        // the viewer paused keeps its card, and so does a card with no next title.
        // The card of a title he may also like has a countdown of its own, and goes away for good with it.
        remediaAlsoLikeUp == nil
            && (remediaIsOver || (playbackState != .paused && nextEpisode != nil))
            && RemediaUpNextWait.runs(card: postVideoState, counting: countdownSeconds > 0 && !isCountdownPaused)
    }
}
