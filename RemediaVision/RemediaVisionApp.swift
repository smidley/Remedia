// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

@main
struct RemediaVisionApp: App {
    @StateObject private var app: AppSession
    /// The one player, shared by the browse window, the player window and the cinema.
    @StateObject private var playback = VisionPlaybackController()
    /// Up to four channels at once, in a window of their own.
    @StateObject private var multiview = VisionMultiview()
    @State private var cinemaStyle: any ImmersionStyle = .full

    init() {
        HostPlatform.installVision()
        ClientHost.prefetchImage = { _ = await VisionArtworkCache.shared.image(for: $0) }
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
        WindowGroup(id: VisionScene.browse.id) {
            VisionRootView()
                .visionSceneDirector(.browse)
                .visionPlaybackAlert(playback)
                .onAppear {
                    playback.app = app
                    playback.multiview = multiview
                    #if DEBUG
                    playback.playForWalk()
                    #endif
                }
                .environmentObject(app)
                .environmentObject(app.browse)
                .environmentObject(playback)
                .environmentObject(multiview)
        }

        WindowGroup(id: VisionMultiview.windowID) {
            VisionMultiviewView()
                .environmentObject(multiview)
        }
        .defaultSize(width: 1280, height: 760)
        // A grid from a session before has no channels to show.
        .restorationBehavior(.disabled)

        WindowGroup(id: VisionScene.player.id, for: String.self) { _ in
            VisionPlayerWindow()
                .environmentObject(playback)
        }
        .defaultSize(width: 1280, height: 720)
        .windowResizability(.contentSize)
        // A player window from a session before has no title to show.
        .restorationBehavior(.disabled)

        ImmersiveSpace(id: VisionScene.cinema.id) {
            VisionCinema()
                .environmentObject(playback)
        }
        .immersionStyle(selection: $cinemaStyle, in: .full)
    }
}
