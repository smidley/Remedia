// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// The subtitle Delay stepper's value, sticky per media: a title's key is `OldNames.subtitleDelayPrefix`
/// and its rating key, a channel's "live:<channelId>". Positive shows subtitles later.
nonisolated enum SubtitleDelay {
    /// One stepper press worth of delay, in seconds.
    static let step: Double = 0.1
    /// Largest delay either way. The engine keeps image subtitles this far behind and ahead.
    static let max: Double = 15

    private static let mapKey = "subtitleDelayByMedia"

    /// The key a title's delay is kept under.
    static func key(forRatingKey ratingKey: String?) -> String {
        "\(OldNames.subtitleDelayPrefix)\(ratingKey ?? "unknown")"
    }

    /// The key a Live TV channel's delay is kept under.
    static func key(forChannel id: String) -> String { "live:\(id)" }

    /// Stored delay for a media key; 0 when never adjusted.
    static func delay(forKey key: String) -> Double {
        let map = UserDefaults.standard.dictionary(forKey: mapKey) as? [String: Double]
        return Swift.min(Swift.max(map?[key] ?? 0, -max), max)
    }

    /// Persists `value` for `key`. A value of 0 removes the entry so the map
    /// only holds media the user actually adjusted.
    static func setDelay(_ value: Double, forKey key: String) {
        var map = (UserDefaults.standard.dictionary(forKey: mapKey) as? [String: Double]) ?? [:]
        if abs(value) < step / 2 {
            map.removeValue(forKey: key)
        } else {
            map[key] = value
        }
        UserDefaults.standard.set(map, forKey: mapKey)
    }

    /// Rounds a raw delay to one decimal so repeated ±0.1 steps can't drift
    /// into binary-fraction noise (0.30000000000000004), within ±max.
    static func rounded(_ value: Double) -> Double {
        Swift.min(Swift.max((value * 10).rounded() / 10, -max), max)
    }

    /// "0.0s", "+0.3s", "-1.2s": the stepper's centre label.
    static func formatted(_ value: Double) -> String {
        if abs(value) < step / 2 { return "0.0s" }
        return String(format: "%+.1fs", value)
    }
}
