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
//  watched. While the title still plays its credits the card stays for as long as they do.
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

    /// Whether the wait runs: the card is up, the title is over, and no countdown is running.
    static func runs(card: PostVideoState, over: Bool, counting: Bool) -> Bool {
        card == .showingEpisodeSummary && over && !counting
    }

    private weak var player: UniversalPlayerViewModel?
    private var watching: AnyCancellable?
    private var wait: Task<Void, Never>?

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
        guard wait == nil else { return }
        wait = Task { [weak self] in
            repeat {
                try? await Task.sleep(for: Self.patience)
                if Task.isCancelled { return }
            } while self?.player?.remediaIsHandingOver == true
            guard let self else { return }
            self.wait = nil
            if let player = self.player, player.remediaUpNextWaits { player.closePostVideo() }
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
        RemediaUpNextWait.runs(card: postVideoState, over: remediaIsOver,
                               counting: countdownSeconds > 0 && !isCountdownPaused)
    }
}
