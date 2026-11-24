// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSkipOffer.swift
//  Remedia
//
//  A skip button has the screen and focus to itself from the moment it is offered, so that one
//  press of Select skips.
//
//  The player has that state: with its controls away the button stands alone at the lower
//  right and holds focus, so Select skips (`skipPillOwnsFocus`). But a title opens with its
//  controls up for eight seconds, and an intro is most often in those seconds. For that long the
//  button sat small among the controls with focus on nothing, where Select pauses.
//
//  So controls that are up with nobody in them give way when a skip button comes on offer: at
//  once while the title plays, else at its first frame. Once for each offer, so controls brought
//  back while the button is still there stay, and controls somebody is in are theirs. What
//  follows is that state: Select skips, Left and Right seek behind the button, Up or
//  Down bring the controls back with the button among them, and Menu puts the button away.
//
//  Nothing is animated here: the controls fade as they do whenever they go.
//
//  What an Apple TV does with focus is not what a simulator shows, and this was seen in a
//  simulator only. So each offer writes one line to the log, a second on: what became of the
//  controls, whether the button holds focus, and how wide it is (`line`).
//

import Combine
import UIKit

@MainActor
enum RemediaSkipOffer {
    /// Where an offer says how it went: the log, so a log sent from an Apple TV says what focus
    /// did there. A test puts its own in.
    static var note: (String) -> Void = { DiagLog.notice(.playback, $0) }
    /// How long after an offer the button is looked at. The controls' fade and the move of focus
    /// are over by then.
    static let settle: TimeInterval = 1

    /// Follows a player for as long as the answer is kept, and puts its controls away as `Rule`
    /// says. Any skip button counts (an intro's, a recap's, the credits', an ad's), since each is
    /// there to be pressed once. `button` is the skip button, for the log's line.
    static func follow(_ player: UniversalPlayerViewModel, button: @escaping () -> UIView? = { nil }) -> AnyCancellable {
        var rule = Rule()
        return player.$showSkipButton.combineLatest(player.$playbackState)
            .receive(on: DispatchQueue.main)
            .sink { [weak player] offered, state in
                guard let player else { return }
                let inUse = player.controlsFocusActive || player.isScrubbing || player.isRailPanelOpen
                    || player.postVideoState != .hidden
                guard let controls = rule.decides(offered: offered, playing: state == .playing,
                                                  controlsUp: player.showControls, inUse: inUse) else { return }
                if controls == .gaveWay { player.showControls = false }
                let kind = kind(of: player.activeMarker)
                DispatchQueue.main.asyncAfter(deadline: .now() + settle) { [weak player] in
                    guard let player, let button = button() else { return }
                    let focused = UIFocusSystem.focusSystem(for: button)?.focusedItem
                    note(line(kind: kind, controls: controls, standing: player.showSkipButton, inFocus: button.isFocused,
                              focused: focused.map { String(describing: type(of: $0)) } ?? "nothing", width: button.bounds.width))
                }
            }
    }

    /// The kind of marker a button skips, in a word of the app's own: never a word a server sent.
    private static func kind(of marker: TitleMarker?) -> String {
        guard let marker else { return "none" }
        return marker.isIntro ? "intro" : marker.isCredits ? "credits" : marker.isRecap ? "recap" : marker.isCommercial ? "ad" : "other"
    }

    /// One line for the log: what became of the controls when the button was offered, and a
    /// second later whether the button holds focus (or what does) and how wide it is. A button
    /// 0 pt wide is not drawn. It holds the kind of marker, a view's class and a number: no title.
    static func line(kind: String, controls: Rule.Controls, standing: Bool, inFocus: Bool, focused: String, width: CGFloat) -> String {
        let offered = "Skip button (\(kind)): offered with the controls \(controls.rawValue). "
        guard standing else { return offered + "It was gone a second later." }
        return offered + (inFocus ? "In focus" : "Not in focus (focus is on \(focused))") + ", \(Int(width)) pt wide."
    }

    /// What becomes of the controls, asked each time the offer or the playing changes.
    struct Rule {
        /// What became of the controls at an offer, in the log's words.
        enum Controls: String {
            case gaveWay = "up, which gave way"
            case stayed = "up, which stayed"
            case away
        }

        /// A button came on offer and the title has not played since.
        private var waits = false
        private var wasOffered = false

        /// Settled once for each offer, at the first moment the title plays with the button on
        /// offer, and nil at any other moment. Only controls that are up with nobody in them
        /// give way.
        mutating func decides(offered: Bool, playing: Bool, controlsUp: Bool, inUse: Bool) -> Controls? {
            if offered != wasOffered { waits = offered }
            wasOffered = offered
            guard waits, playing else { return nil }
            waits = false
            return !controlsUp ? .away : inUse ? .stayed : .gaveWay
        }
    }
}
