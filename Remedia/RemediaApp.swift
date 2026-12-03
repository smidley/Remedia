// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  RemediaApp.swift
//  Remedia
//
//  Created by Bain Gurley on 11/28/25.
//

import SwiftUI
import Sentry

// MARK: - App

@main
struct RemediaApp: App {
    init() {
        HostPlatform.installUIKit()
        StartupTimer.arm()
        StartupTimer.mark("RemediaApp.init")
        ImageQuality.screenPixels = min(3840, Int(max(UIScreen.main.nativeBounds.width, UIScreen.main.nativeBounds.height)))   // Remedia: the width a full-size picture is asked for
        RemediaLaunchClip.arm()   // Remedia: the brand clip plays over the app's first five seconds
        RemediaProfileGate.shared.arm()   // Remedia: with two Jellyfin users saved the app asks who is watching, or goes to its start user, before it shows anything
        // Other servers' library settings belong to their own users, so they load with the sign-in.
        MediaProviderRegistry.shared.onSecondaryProvidersChanged = { providers in
            LibrarySettingsManager.shared.setProviderScopes(providers
                .sorted { $0.id < $1.id }
                .map { .init(providerID: $0.id, accountID: $0.accountID) })
        }
        // Default the Home hero ON for fresh installs (and any user who hasn't
        // explicitly toggled it). The home reads this via UserDefaults.bool(),
        // which returns false for an unset key, so register the default here
        // before any read. An explicit user choice still wins.
        UserDefaults.standard.register(defaults: ["showHomeHero": true])
        SkipLengthKeys.migrateLegacyKeys()
        // Every surface is dark artwork, so menus, popups and alerts stay dark in Light mode
        // too; Settings alone follows the system. On the window: SwiftUI's preferredColorScheme
        // never reached UIKit's presented popups.
        NotificationCenter.default.addObserver(forName: UIWindow.didBecomeVisibleNotification,
                                               object: nil, queue: .main) { note in
            let window = note.object as? UIWindow
            MainActor.assumeIsolated { window?.overrideUserInterfaceStyle = .dark }
        }
        // Start the path monitor now; its first reading arrives after a delay.
        _ = NetworkPathMonitor.shared

        JellyfinSession.onChanged = { ServerDataStore.shared.reload() }
        OtherServerKind.installLiveSessionClosers()
        ContinueWatchingRow.shared.fetchShowKeys = { providerID, showIDs in
            await MediaProviderRegistry.shared.provider(for: providerID)?.showIdentityKeys(for: showIDs) ?? [:]
        }
        ContinueWatchingRow.shared.onResolved = { await TopShelfFeed.refresh() }
        Self.startCloudSync()

        #if !DEBUG
        // Sentry starts 3 s after launch: in init() its uploads beat the network
        // (`NECP [22]`, `-1000 bad URL`) and its swizzling cost the launch. A crash before then is lost.
        // Read here, on the main actor, where the local `Secrets` is isolated.
        // Remedia: the template's placeholder counts as no DSN.
        let hasDSN = SentryStartup.isConfigured(Secrets.sentryDSN)
        Task.detached(priority: .utility) {
            // No DSN (Secrets.swift is local): skip Sentry so SentryBridge calls no-op.
            guard hasDSN else { return }
            try? await Task.sleep(for: .seconds(3))
            await Self.startSentry()
        }
        #endif

        let info = Bundle.main.infoDictionary ?? [:]
        DiagLog.notice(.launch, "Launch \(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?")) tvOS \(ProcessInfo.processInfo.operatingSystemVersionString) signed_in=\(JellyfinSession.account != nil) setup=\(UserDefaults.standard.bool(forKey: "setupComplete"))")

        // NowPlayingService disabled — AVPlayerViewController handles Now Playing natively.
        // NowPlayingService.shared.initialize()

        // Emit the AppLaunch perf event so launch time, memory, and scroll
        // smoothness can be correlated in Instruments traces.
        Task { @MainActor in
            Perf.event(.appLaunch, message: "init")
        }
    }

    /// iCloud sync: stores that cache a synced key reload when the cloud changes it.
    private static func startCloudSync() {
        CloudSync.onPreferencesApplied = { keys in
            func touched(_ prefixes: [String]) -> Bool { keys.contains { key in prefixes.contains { key.hasPrefix($0) } } }
            if touched(["hiddenLibraryKeys", "libraryOrder", "librarySortOptions"]) {
                LibrarySettingsManager.shared.reloadFromDefaults()
            }
            if touched(["hiddenHomeRowIdentifiers"]) {
                NotificationCenter.default.post(name: HomeRowSettings.changedNotification, object: nil)
            }
        }
        // The Live TV store re-keys old URL-named M3U favorites when it starts. That must finish before the
        // first sync pass, or a playlist URL with its login could be uploaded as a channel id.
        _ = LiveTVDataStore.shared
        // Sources that arrive from iCloud finish the setup landing, so a new Apple TV opens on Home.
        CloudSync.onAccountsChanged = {
            if SetupLandingViewController.hasAnySource { UserDefaults.standard.set(true, forKey: "setupComplete") }
        }
        CloudSync.shared.start()
    }

    #if !DEBUG
    /// Starts Sentry. MUST be main-actor isolated: `SentrySDK.start` builds the
    /// SDK's dependency container, which reads `UIApplication.applicationState`
    /// and installs swizzling + session / app-hang tracking. Called from the
    /// deferred `Task.detached` above it tripped the Main Thread Checker twice on
    /// every device launch ("UI API called on a background thread"). Only the
    /// start call is hoisted — the 3s deferral that keeps launch logs clean stays.
    @MainActor
    private static func startSentry() {
        SentryStartup.start(platform: .tvOS) { options in
            // Partial stalls were a third of all hang events and never led to a fix.
            options.enableReportNonFullyBlockingAppHangs = false
        }

        // Seed the App Hang triage scope so the very first hang event after
        // launch already carries a screen tag. Updated thereafter via
        // AppHangContext as the user navigates and plays.
        // Already on the main actor here, so no hop.
        AppHangContext.setScreen("launch")

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(60))
            SettingsUsageTelemetry.sendIfDue()
        }
    }
    #endif

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(MediaProviderRegistry.shared)
                .environment(MetadataSourceRegistry.shared)
                // A scene-based app gets URLs here; UIKit never calls the app
                // delegate's open-URL methods for it.
                .onOpenURL { DeepLinkHandler.shared.handle(url: $0) }
        }
    }
}
