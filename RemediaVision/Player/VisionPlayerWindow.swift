// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI
import UIKit

/// The player window's scene: the picture with its captions and end card, and the controls in an
/// ornament below the window. "In your room", and Away when the cinema keeps the window
/// (`VisionCinemaFallback.windowInDarkSpace`).
struct VisionPlayerWindow: View {
    @EnvironmentObject private var controller: VisionPlaybackController
    @StateObject private var chrome = VisionChromeTimer()

    var body: some View {
        Group {
            if controller.session != nil {
                VisionPlayerContent(surfaceMode: .window, chrome: chrome)
                    .ornament(visibility: chrome.visible ? .visible : .hidden, attachmentAnchor: .scene(.bottom),
                              contentAlignment: .top) {
                        VisionPlayerControls(chrome: chrome)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                            .glassBackgroundEffect()
                    }
            } else {
                Color.black
            }
        }
        .background(.black)
        // In your room the surroundings dim while a title is up, paused too, as Apple's TV app does.
        .preferredSurroundingsEffect(VisionCinemaRules.dimsRoom(hasSession: controller.session != nil,
                                                                isOver: controller.title?.isOver == true) ? .systemDark : nil)
        .visionSceneDirector(.player)
        // With the browse window away (the cinema keeping this window in the dark), a title that
        // fails to start is said here.
        .visionPlaybackAlert(controller, shown: !controller.wantedScenes.contains(.browse))
    }
}

// MARK: - Scenes

extension View {
    /// Opens and closes the browse window, the player window and the cinema as the controller asks,
    /// and tells it when `scene` goes away. On every scene's root, so one is always there to act.
    func visionSceneDirector(_ scene: VisionScene) -> some View {
        modifier(VisionSceneDirector(scene: scene))
    }
}

extension View {
    /// The alert for a title that failed to start: on the browse window, where the play began, and
    /// on the player window while the browse window is away.
    func visionPlaybackAlert(_ controller: VisionPlaybackController, shown: Bool = true) -> some View {
        alert("Couldn't Play",
              isPresented: Binding(get: { shown && controller.playbackError != nil },
                                   set: { if !$0 { controller.playbackError = nil } }),
              actions: { Button("OK") {} },
              message: { Text(controller.playbackError ?? "") })
    }
}

private struct VisionSceneDirector: ViewModifier {
    let scene: VisionScene
    @EnvironmentObject private var controller: VisionPlaybackController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    /// The window scene this content is in, once it is in one.
    @State private var instance: ObjectIdentifier?
    /// The cinema has no window scene to name it: its content's own identity does.
    @State private var space = VisionSceneToken()
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .onChange(of: controller.wantedScenes) { apply() }
            // The browse window reconciles what is really shown when it comes up.
            .onAppear {
                if scene == .cinema { controller.sceneShown(space.id) }
                if controller.sceneAppeared(scene) { apply() }
            }
            // A disappearing scene gets no onChange, and the cinema the system dismissed may be
            // the last one up, so it brings back what is wanted itself.
            .onDisappear {
                if controller.sceneGone(scene, instance: scene == .cinema ? space.id : instance) { apply() }
            }
            // The cinema can go with no onDisappear too: its space going to the background (the
            // system, the Digital Crown, the app left) does the same, once.
            .onChange(of: phase) { _, phase in
                if scene == .cinema, phase == .background, controller.cinemaWentToBackground(space.id) { apply() }
            }
            // A window closed can end its scene with no onDisappear: its disconnect does the same,
            // once. The other scenes follow `wantedScenes`. The cinema is an immersive space,
            // with no window scene to watch: its phase stands in.
            .background {
                if scene != .cinema {
                    VisionSceneGoneProbe(shown: { id in
                        if instance != id { instance = id }
                        controller.sceneShown(id)
                    }, gone: { [controller, scene] id in controller.sceneGone(scene, instance: id) })
                }
            }
    }

    private func apply() {
        let steps = controller.claimSceneSteps()
        guard !steps.open.isEmpty || !steps.dismiss.isEmpty else { return }
        let controller = controller
        Task { @MainActor in
            // The new scenes first, so the old ones never leave the app with none.
            for scene in steps.open {
                switch scene {
                case .browse:
                    openWindow(id: scene.id)
                    continue
                case .player:
                    // One value, so asking again brings the same window forward.
                    openWindow(id: scene.id, value: VisionScene.playerWindowValue)
                    continue
                case .cinema:
                    break
                }
                if case .opened = await openImmersiveSpace(id: scene.id) { continue }
                controller.cinemaFailedToOpen(keeping: steps.dismiss)
                return
            }
            // This scene last: once it goes, nothing is left here to carry on.
            let own = scene
            for scene in steps.dismiss.filter({ $0 != own }) + steps.dismiss.filter({ $0 == own }) {
                switch scene {
                case .browse: dismissWindow(id: scene.id)
                case .player: dismissWindow(id: scene.id, value: VisionScene.playerWindowValue)
                case .cinema: await dismissImmersiveSpace()
                }
            }
        }
    }
}

// MARK: - Picture

/// Hosts the controller's render surface for a mode; the engine draws into it.
struct VisionPlayerSurface: UIViewRepresentable {
    let surface: UIView

    final class Container: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            subviews.forEach { $0.frame = bounds }
        }
    }

    func makeUIView(context: Context) -> Container {
        let container = Container()
        container.backgroundColor = .black
        return container
    }

    func updateUIView(_ container: Container, context: Context) {
        guard surface.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        container.addSubview(surface)
        container.setNeedsLayout()
    }
}

/// When the controls show: a tap brings them up, and they go after 3 s while a title plays.
/// Paused or failed keeps them up. The Mac player's rule. Every input comes through here, so it
/// also drops the pause screen (`pause`).
@MainActor
final class VisionChromeTimer: ObservableObject {
    @Published var visible = true
    let pause = VisionPauseScreen()
    private var hideTask: Task<Void, Never>?

    func poke(playing: Bool) {
        pause.input()
        visible = true
        hideTask?.cancel()
        guard playing else { return }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.visible = false
        }
    }

    func stop() {
        hideTask?.cancel()
        pause.stop()
    }
}

/// The picture, its captions and the end card: the same in the window and on the cinema's screen.
struct VisionPlayerContent: View {
    let surfaceMode: VisionWatchMode
    @ObservedObject var chrome: VisionChromeTimer
    @EnvironmentObject private var controller: VisionPlaybackController

    var body: some View {
        ZStack {
            Color.black
            VisionPlayerSurface(surface: controller.surface(for: surfaceMode))
            if let title = controller.title {
                VisionTitleOverlay(session: title, player: title.player, chrome: chrome)
            } else if let live = controller.channel {
                VisionLiveOverlay(session: live, player: live.player, chrome: chrome)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .contentShape(Rectangle())
        .onTapGesture { chrome.poke(playing: controller.title?.player.state == .playing || controller.channel != nil) }
        .onDisappear { chrome.stop() }
    }
}

private struct VisionTitleOverlay: View {
    @ObservedObject var session: VisionPlayback
    @ObservedObject var player: AetherPlayer
    @ObservedObject var chrome: VisionChromeTimer

    var body: some View {
        ZStack {
            // Over the picture and under the captions, the scrub picture and the end card.
            VisionTitlePauseScreen(session: session, player: player, pause: chrome.pause)
            VisionCaptionView(player: player)
            // Over the picture and not in the controls: an ornament cuts off what reaches past it,
            // and the bar must not move under a drag.
            VisionScrubPictureView(scrub: session.scrubPicture, duration: duration)
            if let failure {
                VisionFailureCard(message: failure, canRetry: session.serverStopReason == nil && player.canRetry,
                                  retry: session.retry)
            } else if player.state == .loading || player.isBuffering {
                ProgressView().controlSize(.large)
            }
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    if let card = session.endCard {
                        VisionEndCardView(card: card, session: session)
                    } else if let marker = session.activeMarker, MarkerSkipMode.current(for: marker.type ?? "") != .off {
                        Button("Skip \(marker.displayName)") { session.skip(marker) }
                    }
                }
            }
            .padding(32)
        }
        .onChange(of: player.state == .playing, initial: true) { _, playing in chrome.poke(playing: playing) }
        .onChange(of: player.state == .paused, initial: true) { _, paused in chrome.pause.follow(paused: paused) }
    }

    private var duration: Double { player.duration > 0 ? player.duration : session.request.item.durationSeconds }

    private var failure: String? {
        if let reason = session.serverStopReason { return reason }
        if case .failed(let message) = player.state { return message }
        return nil
    }
}

/// The pause screen of the title that plays, while it is paused long enough and nothing else owns
/// the picture: no end card, and no failure.
private struct VisionTitlePauseScreen: View {
    @ObservedObject var session: VisionPlayback
    @ObservedObject var player: AetherPlayer
    @ObservedObject var pause: VisionPauseScreen

    var body: some View {
        // The tier follows the paused state, so playing takes it away in the tier's own fade.
        if pause.tier != .frame, session.endCard == nil, session.serverStopReason == nil {
            VisionPauseScreenView(
                content: VisionPauseContent(metadata: session.request.item, item: session.request.providerPlayback?.item),
                tier: pause.tier, position: player.pendingSeekTarget ?? player.currentTime,
                duration: player.duration > 0 ? player.duration : session.request.item.durationSeconds)
            .transition(.opacity)
        }
    }
}

private struct VisionLiveOverlay: View {
    @ObservedObject var session: VisionLivePlayback
    @ObservedObject var player: AetherPlayer
    @ObservedObject var chrome: VisionChromeTimer

    var body: some View {
        ZStack {
            VisionCaptionView(player: player)
            if let notice = session.notice {
                VisionFailureCard(message: notice, canRetry: true, retry: session.retry)
            } else if case .failed(let message) = player.state {
                VisionFailureCard(message: message, canRetry: player.canRetry, retry: session.retry)
            } else if player.state == .loading || player.isBuffering {
                ProgressView().controlSize(.large)
            }
        }
        .onChange(of: player.state == .playing, initial: true) { _, playing in chrome.poke(playing: playing) }
    }
}

private struct VisionFailureCard: View {
    let message: String
    let canRetry: Bool
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle)
            Text(message).multilineTextAlignment(.center)
            if canRetry { Button("Try Again", action: retry) }
        }
        .padding(32)
        .frame(maxWidth: 520)
        .glassBackgroundEffect()
    }
}

/// Up Next or You May Also Like, at the end of a title.
private struct VisionEndCardView: View {
    let card: VisionEndCard
    let session: VisionPlayback

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch card {
            case .upNext(let title, let countdown):
                Text("Up Next").font(.headline).foregroundStyle(.secondary)
                Text(title).font(.title3).lineLimit(2)
                HStack {
                    Button(countdown.map { String(localized: "Play Next in \($0)") } ?? String(localized: "Play Next"),
                           action: session.playNext)
                    Button("Dismiss", action: session.cancelUpNext)
                }
            case .alsoLike(let title, let why):
                Text(RemediaAlsoLike.heading).font(.headline).foregroundStyle(.secondary)
                Text(title).font(.title3).lineLimit(2)
                if let why { Text(why).font(.callout).foregroundStyle(.secondary) }
                HStack {
                    Button(RemediaAlsoLike.play, action: session.playAlsoLike)
                    Button("Dismiss", action: session.dismissAlsoLike)
                }
            }
        }
        .padding(24)
        .frame(width: 420, alignment: .leading)
        .glassBackgroundEffect()
    }
}

// MARK: - Controls

/// Play and pause, skips, the scrubber, tracks, the mode switch and Close: in the window's
/// ornament, and under the cinema's screen.
struct VisionPlayerControls: View {
    @ObservedObject var chrome: VisionChromeTimer
    @EnvironmentObject private var controller: VisionPlaybackController

    var body: some View {
        if let title = controller.title {
            VisionTitleControls(session: title, player: title.player, chrome: chrome)
        } else if let live = controller.channel {
            VisionLiveControls(session: live, player: live.player, chrome: chrome)
        }
    }
}

private struct VisionTitleControls: View {
    @ObservedObject var session: VisionPlayback
    @ObservedObject var player: AetherPlayer
    @ObservedObject var chrome: VisionChromeTimer
    @State private var scrubValue: Double?
    @AppStorage(SkipLengthKeys.back) private var skipBack = 10
    @AppStorage(SkipLengthKeys.forward) private var skipForward = 30

    private var duration: Double { player.duration > 0 ? player.duration : session.request.item.durationSeconds }
    private var position: Double { scrubValue ?? player.pendingSeekTarget ?? player.currentTime }

    var body: some View {
        VStack(spacing: 10) {
            Text(session.request.item.displayTitle).font(.headline).lineLimit(1)
            if duration > 0 {
                Slider(value: Binding(get: { min(position, duration) }, set: {
                    scrubValue = $0
                    session.scrub(to: $0)
                }), in: 0...duration) { editing in
                    chrome.poke(playing: player.state == .playing)
                    guard !editing, let time = scrubValue else { return }
                    session.endScrub()
                    Task {
                        await player.seek(to: time)
                        scrubValue = nil
                    }
                }
                HStack {
                    Text(VisionTime.format(position))
                    Spacer()
                    Text("-" + VisionTime.format(max(0, duration - position)))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            HStack(spacing: 20) {
                VisionCloseButton()
                Spacer(minLength: 0)
                Button { skip(-Double(skipBack)) } label: { Image(systemName: VisionTime.skipSymbol("gobackward", skipBack)) }
                    .accessibilityLabel("Back \(skipBack) seconds")
                Button { tapped(player.togglePlayPause) } label: {
                    Image(systemName: player.state == .playing ? "pause.fill" : "play.fill").font(.title2)
                }
                .accessibilityLabel(player.state == .playing ? String(localized: "Pause") : String(localized: "Play"))
                Button { skip(Double(skipForward)) } label: { Image(systemName: VisionTime.skipSymbol("goforward", skipForward)) }
                    .accessibilityLabel("Forward \(skipForward) seconds")
                Spacer(minLength: 0)
                VisionPlayerPaneButtons(session: session, chrome: chrome)
                if session.showsChapters {
                    VisionChaptersButton(session: session, chrome: chrome, playing: session.playingChapter(at: position))
                }
                VisionTrackButtons(session: session, chrome: chrome, speed: session)
                VisionContentFilterButton(session: session, filter: session.contentFilter, chrome: chrome)
                VisionSeatButton()
                VisionModeButton()
            }
        }
        .frame(width: VisionTime.controlsWidth)
        .buttonStyle(.borderless)
    }

    private func skip(_ seconds: Double) {
        tapped { Task { await player.skip(by: seconds) } }
    }

    private func tapped(_ action: () -> Void) {
        action()
        chrome.poke(playing: player.state == .playing)
    }
}

/// The picture of the time being dragged to, at the foot of the player's picture, over where the
/// dragged point stands on the seek bar centred under it. Takes no touch.
private struct VisionScrubPictureView: View {
    @ObservedObject var scrub: VisionScrubPicture
    let duration: Double
    private static let size = CGSize(width: 320, height: 180)
    /// Between the picture's foot and the foot of the player's picture.
    private static let gap: CGFloat = 24

    var body: some View {
        GeometryReader { area in
            if scrub.isShowing, duration > 0 {
                let fraction = min(max(scrub.time / duration, 0), 1)
                let half = Self.size.width / 2
                let point = area.size.width / 2 + (fraction - 0.5) * VisionTime.controlsWidth
                let centre = min(max(point, half), max(area.size.width - half, half))
                Group {
                    if let picture = scrub.picture {
                        Image(decorative: picture, scale: 1).resizable().aspectRatio(contentMode: .fit)
                    } else {
                        Color.black.opacity(0.4)
                    }
                }
                .frame(width: Self.size.width, height: Self.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .position(x: centre, y: area.size.height - Self.gap - Self.size.height / 2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The title's chapters, each with its picture where the server gives one, its name and its time;
/// the one that plays is marked, and a pick plays from there.
private struct VisionChaptersButton: View {
    @ObservedObject var session: VisionPlayback
    @ObservedObject var chrome: VisionChromeTimer
    let playing: Int?
    @State private var shown = false

    var body: some View {
        Button { shown = true } label: { Image(systemName: "list.bullet.rectangle") }
            .accessibilityLabel("Chapters")
            // The controls stay up while the list is open.
            .onChange(of: shown) { _, open in
                chrome.pause.hold(open)
                chrome.poke(playing: !open && session.player.state == .playing)
            }
            .popover(isPresented: $shown) {
                ScrollViewReader { list in
                    List(session.chapters) { chapter in
                        Button {
                            session.playChapter(chapter)
                            shown = false
                        } label: {
                            VisionChapterRow(chapter: chapter, playing: chapter.id == playing)
                        }
                        .id(chapter.id)
                    }
                    .onAppear { if let playing { list.scrollTo(playing, anchor: .center) } }
                }
                .frame(width: 460, height: 520)
            }
    }
}

private struct VisionChapterRow: View {
    let chapter: VisionChapter
    let playing: Bool

    var body: some View {
        HStack(spacing: 14) {
            if let url = chapter.imageURL {
                AsyncImage(url: url) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    Color.secondary.opacity(0.2)
                }
                .frame(width: 128, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 4) {
                if playing { Text("Watching").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                Text(chapter.name).lineLimit(2)
                Text(VisionTime.format(chapter.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct VisionLiveControls: View {
    @ObservedObject var session: VisionLivePlayback
    @ObservedObject var player: AetherPlayer
    @ObservedObject var chrome: VisionChromeTimer

    var body: some View {
        VStack(spacing: 10) {
            Text(session.programme?.displayTitle ?? session.channel.name).font(.headline).lineLimit(1)
            // The channel, and when the programme on it runs.
            Text([session.channel.numberAndName, session.programme?.timeRange].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 20) {
                VisionCloseButton()
                Spacer(minLength: 0)
                channelButton(-1, symbol: "chevron.down", label: "Previous Channel")
                Button {
                    player.togglePlayPause()
                    chrome.poke(playing: player.state == .playing)
                } label: {
                    Image(systemName: player.state == .playing ? "pause.fill" : "play.fill").font(.title2)
                }
                .accessibilityLabel(player.state == .playing ? String(localized: "Pause") : String(localized: "Play"))
                channelButton(1, symbol: "chevron.up", label: "Next Channel")
                if !player.liveWindow.isAtLiveEdge { Button("Live", action: session.goLive) }
                Spacer(minLength: 0)
                VisionTrackButtons(session: session, chrome: chrome)
                VisionSeatButton()
                VisionModeButton()
            }
        }
        .frame(width: VisionTime.controlsWidth)
        .buttonStyle(.borderless)
        // A zap from the system's remote commands shows the controls too.
        .onChange(of: session.channel.id) { chrome.poke(playing: true) }
    }

    /// The channel `offset` places along the lineup, switched in place; none with a lineup of one.
    @ViewBuilder
    private func channelButton(_ offset: Int, symbol: String, label: LocalizedStringKey) -> some View {
        if let neighbour = session.neighbour(offset) {
            Button {
                session.zapChannel(by: offset)
                chrome.poke(playing: true)
            } label: {
                Image(systemName: symbol)
            }
            .accessibilityLabel(label)
            .accessibilityValue(neighbour.numberAndName)
        }
    }
}

/// In your room or Away.
private struct VisionModeButton: View {
    @EnvironmentObject private var controller: VisionPlaybackController

    var body: some View {
        Button(action: controller.switchMode) {
            Image(systemName: controller.mode == .window ? "visionpro" : "rectangle.inset.filled")
        }
        .accessibilityLabel(controller.mode == .window ? String(localized: "vision.mode.away", defaultValue: "Away") : String(localized: "In Your Room"))
    }
}

/// Where the viewer sits in the cinema: Front, Middle or Back. Only on the cinema's own screen.
private struct VisionSeatButton: View {
    @EnvironmentObject private var controller: VisionPlaybackController
    @AppStorage(VisionCinemaSeat.key) private var seatValue = VisionCinemaSeat.middle.rawValue

    var body: some View {
        if VisionCinemaRules.showsSeat(mode: controller.mode, fallback: controller.cinemaFallback) {
            Menu {
                Picker(selection: $seatValue) {
                    ForEach(VisionCinemaSeat.allCases, id: \.self) { seat in
                        Text(seat.title).tag(seat.rawValue)
                    }
                } label: {
                    Text(LocalizedStringResource("vision.seat", defaultValue: "Seat"))
                }
            } label: {
                Image(systemName: "chair")
            }
            .accessibilityLabel(Text(LocalizedStringResource("vision.seat", defaultValue: "Seat")))
        }
    }
}

private struct VisionCloseButton: View {
    @EnvironmentObject private var controller: VisionPlaybackController

    var body: some View {
        Button(action: controller.close) { Image(systemName: "xmark") }
            .accessibilityLabel("Close")
    }
}

enum VisionTime {
    /// The width of the player's controls, and so of its seek bar.
    static let controlsWidth: CGFloat = 720

    /// gobackward.N exists for these values; anything else gets the plain glyph.
    static func skipSymbol(_ base: String, _ seconds: Int) -> String {
        [5, 10, 15, 30, 45, 60, 75, 90].contains(seconds) ? "\(base).\(seconds)" : base
    }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600, minutes = total / 60 % 60, secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
}
