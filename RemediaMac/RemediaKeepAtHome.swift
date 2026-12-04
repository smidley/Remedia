// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import AVFoundation

extension AVQueuePlayer {
    /// A theme clip stays on this screen and never keeps the display awake.
    func remediaKeepAtHome() {
        allowsExternalPlayback = false
        preventsDisplaySleepDuringVideoPlayback = false
    }
}
