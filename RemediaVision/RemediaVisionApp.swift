// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import SwiftUI

@main
struct RemediaVisionApp: App {
    init() {
        SkipLengthKeys.migrateLegacyKeys()
        MediaProviderRegistry.shared.populateFromCurrentAuth()
        _ = NetworkPathMonitor.shared
        // The Live TV store re-keys old URL-named M3U favorites when it starts. That must finish
        // before the first sync pass, or a playlist URL with its login could be uploaded as a channel id.
        _ = LiveTVDataStore.shared
        CloudSync.shared.start()
        LiveTVDataStore.shared.startBackgroundPreload()
    }

    var body: some Scene {
        WindowGroup {
            Text("Remedia")
        }
    }
}
