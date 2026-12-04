// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import AVFoundation

extension AVQueuePlayer {
    /// visionOS has neither an external display to hand a clip to nor a display to keep awake.
    func remediaKeepAtHome() {}
}
