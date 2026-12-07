// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

@main
struct RemediaVisionApp: App {
    @StateObject private var app: AppSession
    /// The one player, shared by the browse window, the player window and the cinema.
    @StateObject private var playback = VisionPlaybackController()
    /// Up to four channels at once, in a window of their own.
    @StateObject private var multiview = VisionMultiview()
    /// Who is watching: when the window asks, and entering the profile picked.
    @StateObject private var profiles = VisionProfileGate()
    /// The browse window's row and pages, kept while the window is closed for Away.
    @StateObject private var paths = VisionPaths()
    @Environment(\.scenePhase) private var scenePhase
    /// Away opens at full, and the Digital Crown dials it down to let the room back in at the
    /// edges; the screen stays where it is.
    @State private var cinemaStyle: any ImmersionStyle = Self.cinemaDial
    private static var cinemaDial: ProgressiveImmersionStyle { .progressive(0.2...1.0, initialAmount: cinemaStart) }
    #if DEBUG
    /// A walk can open the cinema part way (`REMEDIA_VISION_IMMERSION=<0.2...1>`): a simulator has no Crown to turn.
    private static var cinemaStart: Double {
        ProcessInfo.processInfo.environment["REMEDIA_VISION_IMMERSION"].flatMap(Double.init) ?? 1.0
    }
    #else
    private static let cinemaStart = 1.0
    #endif

    init() {
        HostPlatform.installVision()
        ClientHost.prefetchImage = { _ = await VisionArtworkCache.shared.image(for: $0) }
        // Identity lands before anything builds a request: ClientIdentity values are baked into every header.
        SkipLengthKeys.migrateLegacyKeys()
        ClientIdentity.platform = "visionOS"
        ClientIdentity.deviceName = "Apple Vision Pro"
        MediaProviderRegistry.shared.populateFromCurrentAuth()
        let session = AppSession()
        // Home as the user last read it is drawn at the next start while the server is read.
        session.browse.homeKeep = RemediaHomeKeeping()
        _app = StateObject(wrappedValue: session)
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

    /// Gives a profile switch the window's hooks, follows each read of the servers, and asks who
    /// is watching at a start.
    private func followProfiles() {
        guard !profiles.isFollowed else { return }
        profiles.isFollowed = true
        let app = app, playback = playback, multiview = multiview
        profiles.forgetBrowse = {
            app.clearContent()
            // What the cards for new titles knew is the user before's.
            VisionNewTitles.look.forget()
        }
        profiles.reloadBrowse = { Task { await app.refresh() } }
        profiles.sessionChanged = {
            app.contentSessionChanged()
            Task { await app.refresh() }
        }
        profiles.closesWhatIsOpen = {
            playback.close()
            multiview.closeAll()
        }
        VisionNewTitles.wire(browse: app.browse, refresh: { Task { await app.refresh() } },
                             asking: { profiles.isUp }, playing: { VisionNewTitles.isPlaying(playback, multiview) })
        let before = app.browse.afterRefresh
        app.browse.afterRefresh = {
            await before?()
            VisionProfileGate.serversChanged(signedIn: true)
            VisionNewTitles.serversChanged(signedIn: true)
        }
        // The first read of the servers may have ended before this ran.
        VisionProfileGate.serversChanged(signedIn: JellyfinSession.account != nil)
        VisionNewTitles.serversChanged(signedIn: JellyfinSession.account != nil)
        profiles.arm()
    }

    var body: some Scene {
        WindowGroup(id: VisionScene.browse.id) {
            VisionRootView()
                .visionSceneDirector(.browse)
                .visionPlaybackAlert(playback)
                .onAppear {
                    playback.app = app
                    playback.multiview = multiview
                    // No title's clip plays under a title, the cinema, a multiview grid or Who's Watching.
                    VisionClipPreview.follow(playback, multiview, profiles)
                    followProfiles()
                    #if DEBUG
                    playback.playForWalk()
                    #endif
                }
                // A sign-out of the last server: the saved users go with it. A profile switch empties
                // the rows too, with the sign-in still there.
                .onChange(of: app.browse.hasServers) { old, new in
                    if old, !new {
                        profiles.serversLeft(signedIn: JellyfinSession.account != nil) {
                            VisionProfileGate.serversChanged(signedIn: $0)
                            VisionNewTitles.serversChanged(signedIn: $0)
                        }
                    }
                }
                .environmentObject(profiles)
                .environmentObject(paths)
                .environmentObject(app)
                .environmentObject(app.browse)
                .environmentObject(playback)
                .environmentObject(multiview)
        }

        // The app's phase, across every window: the browse window, the player and the cinema. Time
        // away with only the player open asks who is watching too.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { profiles.left() }
            if phase == .active { profiles.returned() }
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
        .immersionStyle(selection: $cinemaStyle, in: Self.cinemaDial)
    }
}
