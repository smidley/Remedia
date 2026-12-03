// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import SwiftUI
import UIKit
import Sentry

@main
struct RemediaiOSApp: App {
    @UIApplicationDelegateAdaptor(IOSAppDelegate.self) private var appDelegate
    @StateObject private var app: AppSession

    init() {
        HostPlatform.installUIKit()
        ClientHost.offline = IOSOfflineHost()
        ClientHost.prefetchImage = { _ = await IOSArtworkCache.shared.image(for: $0) }
        // Identity lands before anything builds a request: ClientIdentity values are baked into every header.
        SkipLengthKeys.migrateLegacyKeys()
        // Designed for iPad on a Mac is this same binary, so without the check
        // the server lists a Mac as an iPad. Shared code never asks; the host does.
        let isMac = ProcessInfo.processInfo.isiOSAppOnMac
        ClientIdentity.platform = isMac ? "macOS" : "iOS"
        ClientIdentity.deviceName = isMac ? "Mac" : UIDevice.current.model   // "iPhone" / "iPad"
        // The signed-in Jellyfin server, rebuilt from their stored accounts.
        MediaProviderRegistry.shared.populateFromCurrentAuth()
        _app = StateObject(wrappedValue: AppSession())
        // Start the path monitor now; its first reading arrives after a delay.
        _ = NetworkPathMonitor.shared
        // The Live TV store re-keys old URL-named M3U favorites when it starts. That must finish before the
        // first sync pass, or a playlist URL with its login could be uploaded as a channel id.
        _ = LiveTVDataStore.shared
        // The iOS views read their synced keys live (@AppStorage), so no reload hook is needed.
        CloudSync.shared.start()
        // Recreates the background session and resumes unfinished downloads.
        IOSDownloadCenter.shared.start()
        IOSDownloadActivity.shared.start()
        // Folds the old single-source settings into the shared store, then
        // warms the guide so the Live TV tab opens with data.
        Task {
            await LiveTVDataStore.shared.migrateLegacyIOSSource(defaults: .standard)
            LiveTVDataStore.shared.startBackgroundPreload()
        }

        #if !DEBUG
        // Deferred and gated exactly like tvOS: the SDK is never started in
        // DEBUG, an empty DSN means Secrets.swift was never filled in locally
        // so there is nothing to start, and the 3s wait keeps the SDK's
        // swizzling and session-tracking cost off the launch path. Trade-off is
        // the same too: a crash inside the first ~3s is not captured.
        Task.detached(priority: .utility) {
            // Remedia: the template's placeholder counts as no DSN.
            guard SentryStartup.isConfigured(Secrets.sentryDSN) else { return }
            try? await Task.sleep(for: .seconds(3))
            await SentryStartup.start(platform: isMac ? .macOS : .iOS) { options in
                // Partial stalls were a third of all hang events and never led to a fix.
                options.enableReportNonFullyBlockingAppHangs = false
            }
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            IOSRootView()
                .environmentObject(app)
                .environmentObject(app.browse)
                .environmentObject(IOSDownloadCenter.shared)
        }
    }
}
