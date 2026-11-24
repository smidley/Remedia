// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaMuteCaptions.swift
//  Remedia
//
//  What the log says about subtitles while the TV is muted, so that a log sent from an Apple
//  TV shows why none came on. Nothing here turns a subtitle on: the player does that, from a flag
//  tvOS keeps with its sound settings (`SystemCaptionsOnMute`, `CaptionsOnMuteLogic`).
//
//  Read from tvOS 27.2's PineBoard, MediaAccessibility and AVFoundation (2026-11-12):
//  - PineBoard counts the TV as muted when every output whose volume it can follow is at 0.
//    An output whose volume it cannot follow never counts.
//  - Muted, with Show When Muted on, it writes `isDisplayingCaptionsOnMute` into
//    `com.apple.preferences-sounds`, and clears it when the mute ends. It is the same name in 27.0.
//  - It also sets the caption display type to Always On. tvOS 27 can keep that setting per app,
//    and did in the simulator: then no other app sees the change. Apple's own player does not
//    wait for it either: inside each app it reads a "system is muted" value through calls
//    with no header.
//  So the flag is the only sign of a mute this app is known to read without an unlisted call.
//  Whether Always On reaches the app on an Apple TV is what `captions_setting` says in a log
//  sent while the TV is muted.
//

import Foundation
import MediaAccessibility

enum RemediaMuteCaptions {
    /// What one reading of the flag did to the title's subtitles.
    enum Outcome: Equatable {
        /// A full track was turned on. `picture` for one drawn as pictures (PGS, VobSub).
        case turnedOn(picture: Bool)
        /// One is on from earlier in this mute.
        case onForTheMute
        /// The viewer's own subtitles were on.
        case onAlready
        /// The title has no full track: none at all, or forced ones only.
        case nothingToShow
        /// The viewer changed subtitles by hand during this mute, and theirs stand.
        case leftAsSet
        /// The mute is over and what was on before it is back.
        case putBack
        case nothingToDo
        /// The title plays as the server's conversion, where the flag is not followed.
        case conversion
    }

    /// `before` and `after` are the subtitle track on either side of the reading (nil is off).
    /// `shownForMute` is the track a mute turned on, while it is still that mute's.
    static func outcome(flagOn: Bool, tracks: [MediaTrack], before: Int?, after: Int?, shownForMute: Int?) -> Outcome {
        guard flagOn else { return after == before ? .nothingToDo : .putBack }
        let on = tracks.first { $0.id == after }
        if after != before, let on { return .turnedOn(picture: !ContentFilterSources.isTextSubtitle(codec: on.codec)) }
        if let on, on.id == shownForMute { return .onForTheMute }
        if let on, !on.isForced { return .onAlready }
        return tracks.contains { !$0.isForced } ? .leftAsSet : .nothingToShow
    }

    /// The reading as a line of the log: the flag, how many of the title's subtitle tracks are
    /// full ones, and what was done. No track's name or language, which can say what the title is.
    static func line(flagOn: Bool, tracks: [MediaTrack], outcome: Outcome) -> String {
        let flag = "Subtitles while muted: flag \(flagOn ? "on" : "off")"
        if outcome == .conversion { return flag + "; not followed, the title plays as the server's conversion" }
        let full = tracks.count { !$0.isForced }
        let listed: String
        switch (full, tracks.count) {
        case (_, 0): listed = "no subtitle track"
        case (0, let all): listed = "no full subtitle track of \(all)"
        case (1, let all): listed = "1 full subtitle track of \(all)"
        case (_, let all): listed = "\(full) full subtitle tracks of \(all)"
        }
        let did: String
        switch outcome {
        case .turnedOn(let picture): did = "turned one on (\(picture ? "pictures" : "text"))"
        case .onForTheMute: did = "one is on for the mute"
        case .onAlready: did = "subtitles were on already"
        case .nothingToShow: did = "nothing to show"
        case .leftAsSet: did = "left as set by hand during this mute"
        case .putBack: did = "put back what was on before"
        case .nothingToDo, .conversion: did = "nothing to do"
        }
        return "\(flag); \(listed); \(did)"
    }

    // MARK: - Send Log

    /// The sound settings this app knows by name: the flag, and what the audio menu reads
    /// (`SystemAudioAdjustment`).
    private static let known = [
        "isDisplayingCaptionsOnMute", "enhanceDialogIsAvailable", "enhanceDialogueLevelsIsAvailable",
        "lateNightModeIsAvailable", "enhancedialog", "enhancedialoguelevel", "latenightmode",
    ]

    /// What Send Log says of tvOS's sound settings, where the flag is kept: how many of them
    /// this app reads, the flag, and two an Apple TV always has. None read means tvOS does not
    /// let the app read them, and then no mute can reach the player. A flag that is "not
    /// there" was never written: tvOS has shown no captions for a mute on this device.
    static func soundSettings(_ settings: [String: Any]?) -> [String: Any] {
        let settings = settings ?? [:]
        let flag: String
        switch settings["isDisplayingCaptionsOnMute"] as? Bool {
        case true?: flag = "on"
        case false?: flag = "off"
        case nil: flag = "not there"
        }
        return [
            "sound_settings_read": settings.count,
            "mute_flag": flag,
            "enhance_dialogue_available": settings["enhanceDialogIsAvailable"] as? Bool ?? false,
            "reduce_loud_sounds_available": settings["lateNightModeIsAvailable"] as? Bool ?? false,
        ]
    }

    /// The same, read now, with the caption setting as this app sees it. Each setting is read
    /// the way the player reads the flag. Asked for the settings as a whole
    /// (`persistentDomain(forName:)`), the app gets only a copy of its own, which it never has.
    static var report: [String: Any] {
        let sound = UserDefaults(suiteName: "com.apple.preferences-sounds")
        let read = known.compactMap { name in sound?.object(forKey: name).map { (name, $0) } }
        var said = soundSettings(Dictionary(uniqueKeysWithValues: read))
        switch MACaptionAppearanceGetDisplayType(.user) {
        case .alwaysOn: said["captions_setting"] = "always on"
        case .automatic: said["captions_setting"] = "automatic"
        default: said["captions_setting"] = "forced only"
        }
        return said
    }
}

/// Writes each change once: the player reads the flag whenever it rebuilds its track lists.
struct RemediaMuteCaptionLog {
    private var last: String?

    /// The line for this reading, or nil when it says nothing the last line did not. `item`
    /// counts the titles this player has played, so each is read afresh. `listed` is false
    /// until the engine has listed the title's tracks.
    mutating func line(item: Int, flagOn: Bool, tracks: [MediaTrack], before: Int?, after: Int?,
                       shownForMute: Int?, onEngine: Bool, listed: Bool) -> String? {
        guard listed || !onEngine else { return nil }
        let outcome = onEngine
            ? RemediaMuteCaptions.outcome(flagOn: flagOn, tracks: tracks, before: before, after: after, shownForMute: shownForMute)
            : .conversion
        // What a reading did is said once. Read again, the same state is nothing new.
        let state: RemediaMuteCaptions.Outcome = switch outcome {
        case .turnedOn: .onForTheMute
        case .putBack: .nothingToDo
        default: outcome
        }
        let key = "\(item) " + RemediaMuteCaptions.line(flagOn: flagOn, tracks: tracks, outcome: state)
        guard key != last else { return nil }
        last = key
        return RemediaMuteCaptions.line(flagOn: flagOn, tracks: tracks, outcome: outcome)
    }
}
