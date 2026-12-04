// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

@main
struct RemediaVisionApp: App {
    @StateObject private var app: AppSession

    init() {
        HostPlatform.installVision()
        // ClientHost.prefetchImage keeps its default: there is no artwork cache yet.
        // Identity lands before anything builds a request: ClientIdentity values are baked into every header.
        SkipLengthKeys.migrateLegacyKeys()
        ClientIdentity.platform = "visionOS"
        ClientIdentity.deviceName = "Apple Vision Pro"
        MediaProviderRegistry.shared.populateFromCurrentAuth()
        _app = StateObject(wrappedValue: AppSession())
        _ = NetworkPathMonitor.shared
        // The Live TV store re-keys old URL-named M3U favorites when it starts. That must finish
        // before the first sync pass, or a playlist URL with its login could be uploaded as a channel id.
        _ = LiveTVDataStore.shared
        CloudSync.shared.start()
        LiveTVDataStore.shared.startBackgroundPreload()

        #if !DEBUG
        // Deferred and gated like the other apps: never in DEBUG, nothing to start without a DSN.
        Task(priority: .utility) { @MainActor in
            guard SentryStartup.isConfigured(Secrets.sentryDSN) else { return }
            try? await Task.sleep(for: .seconds(3))
            SentryStartup.start(platform: .visionOS)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            VisionRootView()
                .environmentObject(app)
                .environmentObject(app.browse)
        }
    }
}
