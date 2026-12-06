// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// The Resume or Restart Prompt, the Apple TV's setting and key: before a title in progress plays
/// from a tile, the top picture or a list, the app asks whether to resume or start again. A title
/// page's own Play asks nothing: From Beginning stands beside it.
nonisolated enum VisionResumePrompt {
    static let key = "promptResumeOrRestart"

    /// Where the title would resume, when the prompt asks; nil to play at once. A resume point is
    /// `WatchProgressPolicy`'s (2% to 90% in), as on the Apple TV.
    static func asks(_ item: MediaItem) -> TimeInterval? {
        let offset = item.userState.viewOffset
        guard UserDefaults.standard.bool(forKey: key), item.isInProgress, offset > 0 else { return nil }
        return offset
    }
}
