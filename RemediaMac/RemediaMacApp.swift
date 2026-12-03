// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import SwiftUI
import Sentry

@main
struct RemediaMacApp: App {
    @StateObject private var app: AppSession
    @StateObject private var playback = MacPlaybackController()

    init() {
        HostPlatform.installAppKit()
        ClientHost.prefetchImage = { _ = await MacArtworkCache.shared.image(for: $0) }
        // Identity lands before anything builds a request: ClientIdentity values are baked into every header.
        SkipLengthKeys.migrateLegacyKeys()
        // "Mac", not the computer's name: the same entry the iOS app on a Mac shows on the server,
        // and a name like "Bain’s MacBook Pro" puts a non-ASCII quote in a request header.
        ClientIdentity.platform = "macOS"
        ClientIdentity.deviceName = "Mac"
        MediaProviderRegistry.shared.populateFromCurrentAuth()
        _app = StateObject(wrappedValue: AppSession())
        _ = NetworkPathMonitor.shared
        // The Live TV store re-keys old URL-named M3U favorites when it starts. That must finish
        // before the first sync pass, or a playlist URL with its login could be uploaded as a channel id.
        _ = LiveTVDataStore.shared
        CloudSync.shared.start()
        LiveTVDataStore.shared.startBackgroundPreload()

        #if !DEBUG
        // Deferred and gated like tvOS and iOS: never in DEBUG, nothing to start without a DSN.
        Task.detached(priority: .utility) {
            // Remedia: the template's placeholder counts as no DSN.
            guard SentryStartup.isConfigured(Secrets.sentryDSN) else { return }
            try? await Task.sleep(for: .seconds(3))
            await SentryStartup.start(platform: .macOS)
        }
        #endif
    }

    var body: some Scene {
        Window("Remedia", id: "main") {
            MacRootView()
                .environmentObject(app)
                .environmentObject(app.browse)
                .environmentObject(playback)
                .frame(minWidth: 1000, minHeight: 640)
        }
        // One window: one player surface, and a remedia:// link has one place to land.
        .defaultSize(width: 1280, height: 800)
        .commands {
            MacShellCommands(browse: app.browse)
            MacPlaybackCommands(playback: playback)
        }

        Settings {
            MacSettingsView()
                .environmentObject(app)
                .environmentObject(app.browse)
                .environmentObject(playback)
        }
    }
}
