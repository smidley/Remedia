// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  ContentView.swift
//  Remedia
//
//  Created by Bain Gurley on 11/28/25.
//

import SwiftUI
import os.log
import UIKit

private let splashLog = Logger(subsystem: "com.smidley.remedia", category: "Splash")

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    #if DEBUG
    /// `REMEDIA_SPLASH=1` shows the launch splash in a debug build.
    private static let launchesWithSplash = ProcessInfo.processInfo.environment["REMEDIA_SPLASH"] != nil
    #else
    private static let launchesWithSplash = true
    #endif
    /// Whether the splash is wanted. Turning false plays its exit; `splashGone` then removes it.
    @State private var showSplash = Self.launchesWithSplash
    @State private var splashGone = !Self.launchesWithSplash

    var body: some View {
        TVSidebarView()
            .modifier(AutoPlayLauncherModifier())
            .overlay {
                if !splashGone {
                    LaunchSplash(finished: !showSplash) { splashGone = true }
                        .ignoresSafeArea()
                }
            }
        .task {
            // Remedia: the launch set-up runs once. SwiftUI starts this task again each time the root view comes back from
            // under a full-screen page, which is each time a player closes: that run made every provider anew and read
            // every server's rows again, over the read the player's own close asks for. A later run still takes the
            // splash down: a root view made a second time starts with one up.
            guard RemediaServerReads.launches() else {
                showSplash = false
                return
            }
            // StartupTimer (not splashLog) so this lands on the same +Nms
            // timeline as the rest of the launch trace.
            StartupTimer.mark("ContentView .task entry (registries next)")
            // Bootstrap the agnostic media layer registries. Touching the
            // metadata registry initializes it (and registers TMDB).
            _ = MetadataSourceRegistry.shared
            MediaProviderRegistry.shared.populateFromCurrentAuth()
            MusicProviderRegistry.shared.populateFromCurrentAuth()
            MusicQueue.shared.configure(registry: MusicProviderRegistry.shared)
            ServerDataStore.shared.reload()
            StartupTimer.mark("registries bootstrapped")
            // Nothing holds the splash: Home draws its rows as they come.
            splashLog.info("Dismissing splash")
            showSplash = false
        }
        // Refresh on every return to .active, so a library added on the server appears.
        .onChange(of: scenePhase) { _, phase in
            DiagLog.notice(.launch, "Scene \(phase)")
            if phase == .active {
                // Remedia: a return to the app carries no news. Its read is made unless one began a moment ago (the launch's own) or the rows were read well within the last minute. Before, every return read them (`reload()`).
                ServerDataStore.shared.remediaReloadOnReturn()
            }
        }
    }
}

/// The launch splash is UIKit (`LaunchSplashView`): its animations must keep their
/// pace while launch holds the main thread. `finished` plays the exit, and `onGone`
/// runs when it has played.
private struct LaunchSplash: UIViewRepresentable {
    let finished: Bool
    let onGone: () -> Void

    func makeUIView(context: Context) -> LaunchSplashView { LaunchSplashView() }

    func updateUIView(_ view: LaunchSplashView, context: Context) {
        if finished { view.finish(completion: onGone) }
    }
}

// MARK: - Debug launch hooks

/// Reads REMEDIA_SCRUBPROBE and runs that measurement harness at launch.
private struct AutoPlayLauncherModifier: ViewModifier {
    @State private var hasLaunched = false

    func body(content: Content) -> some View {
        content
            .task {
                #if DEBUG
                guard !hasLaunched, ProcessInfo.processInfo.environment["REMEDIA_SCRUBPROBE"] != nil else { return }
                hasLaunched = true
                // Unstructured: presenting the player cancels this view's .task.
                let env = ProcessInfo.processInfo.environment
                Task { await AVKitScrubProbe.run(env: env) }
                #endif
            }
    }
}
