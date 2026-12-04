// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import AVFoundation

extension AVQueuePlayer {
    /// A theme clip stays on this screen and never keeps the display awake.
    func remediaKeepAtHome() {
        allowsExternalPlayback = false
        preventsDisplaySleepDuringVideoPlayback = false
    }
}
