// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPlaybackRescue.swift
//  Remedia
//
//  A title that plays its file directly and fails before its first frame is started again, once
//  with its sound made again by the engine and then, once, as the server's conversion.
//  `UniversalPlayerViewModel` went to the conversion only when the engine's `load` threw. The
//  engine also reports a failure on its own, when the Apple TV's player refuses a file it has
//  begun to read, and that report was shown and nothing more. Worse, AetherEngine 7.61.0
//  writes "playing" at the end of `load` over a failure it reported while it waited for the TV to
//  change its display mode: the load returned as if nothing had happened and the title sat
//  buffering until the stall watchdog gave up 40 s later (seen on an Apple TV, 2026-11-10: an AAC
//  track the Apple TV will not open).
//
//  The rule has no timer. The engine reports a failure before the first frame only when its own
//  recoveries are spent, and a session it has failed does not play again. So the report itself is
//  acted on, and a start that is slow but healthy reports nothing and waits as it did before. A
//  failure after the first frame is shown as before.
//
//  The sound comes first since 2026-11-12. A server may have no conversion to give: asked for
//  one, a Jellyfin server sent the file in one continuous stream. And the file this was first seen with
//  needs none. What the Apple TV refuses in it is its sound as it was written (AAC, six channels,
//  a program config element), copied into what Apple's player is handed. The engine can decode a
//  track itself and encode it anew, and does for a track it is shaping, so the title is loaded
//  once more that way before any server is asked (`remakesSound`, `soundChannels`). Infuse and
//  Zuno play that file for the same reason. Run on a Mac with the engine's own tool, the
//  first 60 MB of the file fail with "Cannot Open" as they are, and a second load on that
//  same engine with the cap plays them, six channels kept. Build 7 played the file on an
//  Apple TV (2026-11-12).
//
//  From AetherEngine 7.66.0 the engine makes that kind of sound again by itself on the first
//  load, so that file no longer comes here. The rescue stays for whatever
//  else Apple's player refuses before a first frame.
//

import Foundation

/// One value for each `load` of a title.
struct RemediaPlaybackRescue {
    enum Answer: Equatable {
        /// Show the failure.
        case show
        /// Show nothing. The title's `load` is still running and gets the failure from
        /// `loadReturned`, or its next try is already under way.
        case hold
        /// Start the next try now, this many seconds into the title: its sound made again, or
        /// the server's conversion.
        case fallBack(at: TimeInterval)
    }

    private enum Phase { case waiting, starting, played, rescued }

    private let startTime: TimeInterval
    private let soundRemade: Bool
    private var phase = Phase.waiting
    private var isLoading = true
    private var held: PlayerError?

    /// A title is about to be loaded, to start `startTime` seconds in. `soundRemade`: this load
    /// makes its sound again, so a failed try may have gone before it.
    init(startTime: TimeInterval = 0, soundRemade: Bool = false) {
        self.startTime = startTime
        self.soundRemade = soundRemade
    }

    /// Takes every state the player shows, in order. A title is starting from the engine's
    /// "loading" until it plays. A player that is used again repeats its last state first, which
    /// is the title before's, so nothing ahead of "loading" counts.
    mutating func note(_ state: UniversalPlaybackState) {
        switch (phase, state) {
        case (.waiting, .loading): phase = .starting
        case (.starting, .playing): phase = .played
        default: break
        }
    }

    /// The engine reported `error`. `canFallBack`: a try is left, the sound made again or a
    /// conversion the plan holds.
    mutating func engineFailed(_ error: PlayerError, canFallBack: Bool) -> Answer {
        if phase == .rescued { return .hold }
        // Ahead of this try's "loading" a failure is the try before's, and it has been acted on.
        if phase == .waiting, soundRemade { return .hold }
        guard phase == .starting, canFallBack else { return .show }
        phase = .rescued
        guard isLoading else { return .fallBack(at: startTime) }
        held = error
        return .hold
    }

    /// The title's `load` returned without throwing. Gives the failure the engine reported while
    /// it ran, to be thrown where a failed load is caught: the next try starts there.
    mutating func loadReturned() -> PlayerError? {
        isLoading = false
        defer { held = nil }
        return held
    }

    // MARK: - The sound made again

    /// The most channels a track keeps when the engine makes it again. The engine decodes a track
    /// itself only while it is shaping it, and a cap the track is under is the shaping that changes
    /// it least: 5.1 stays 5.1, and the limiter that comes with any shaping touches only peaks
    /// above -1 dBFS. Eight is no cap to the engine, which would copy the sound again.
    // ponytail: a 7.1 track that needs this is folded to 5.1, as the server's conversion gave it.
    // Seven would keep 6.1, once 6.1 made this way has been heard from an Apple TV.
    static let soundChannels = 6

    /// Whether a start that failed with `error` is tried again in the engine with the sound made
    /// again. Once a title, and only for a failure the engine reports of a file it could open,
    /// which is how a refusal by Apple's player arrives ("nativeItemFailed"). New sound cures
    /// nothing in a file that did not arrive or cannot be read, or in a picture the Apple TV
    /// cannot decode, and a load that hung is not waited for twice.
    static func remakesSound(after error: Error, alreadyRemade: Bool) -> Bool {
        guard !alreadyRemade, let kind = (error as? PlayerError)?.engineKind else { return false }
        return DirectPlayFailureKind(engineKind: kind) == .runtimeFatal
    }
}
