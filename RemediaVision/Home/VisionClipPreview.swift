// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import AVFoundation
import Combine
import SwiftUI
import UIKit

/// A title's clips, as the Apple TV plays them: in a top picture once the picture has been on screen
/// for the rest (`RemediaClipPlan.rest`), and behind a film's or a show's own page. Its shortest trailer
/// that plays as the file is, cut at 45 seconds, then each theme video once, muted unless the sound
/// button is on, each dissolving in over the picture. A season's or an episode's page has one theme
/// video that loops. There is no remote focus here: a top picture is rested on while it is on screen
/// in a window in front.
///
/// The shared theme player, `ThemeBackdrop`, still says whether a clip may play at all (the system's
/// video previews and Reduce Motion, the app in front). This adds the place's switch in Settings
/// (`RemediaTeasers`) and the player being open, and plays a title's clips one after the other.
@MainActor
final class VisionClipPreview: ObservableObject {
    enum Place { case topPicture, titlePage, themeLoop }

    /// The rules are `RemediaClipPlan`'s; a test hands in its own.
    static var rest = RemediaClipPlan.rest
    static var cut = RemediaClipPlan.cut
    static var clips: @MainActor @Sendable (MediaItemRef, Place) async throws -> [RemediaHeroClip] = { title, place in
        try await (MediaProviderRegistry.shared.provider(for: title.providerID) as? JellyfinProvider)?
            .remediaHeroClips(for: title, themesOfAnyKind: place == .titlePage) ?? []
    }
    static var shuffled: @MainActor ([RemediaHeroClip]) -> [RemediaHeroClip] = { $0.shuffled() }
    static var address: @MainActor @Sendable (RemediaHeroClip) async throws -> URL? = { clip in
        try await (MediaProviderRegistry.shared.provider(for: clip.ref.providerID) as? JellyfinProvider)?
            .remediaHeroURL(for: clip)
    }
    /// A clip gives way this long before its end, so its picture has dissolved by then.
    static var lead: TimeInterval = VisionClipView.fade + 0.25
    /// How long a clip's picture may stand still before the visit ends on the picture.
    static var still: Duration = .seconds(3)
    /// How long a clip has to begin to move.
    static var start: Duration = .seconds(15)
    /// Whether a title, the cinema or a multiview grid is open: no clip plays then. The app says.
    static var playerIsOpen: @MainActor () -> Bool = { false }

    let place: Place

    private(set) lazy var backdrop: ThemeBackdrop = {
        let allows: @MainActor () -> Bool = { [place] in
            guard ThemeBackdrop.systemAllowsVideo, !Self.playerIsOpen() else { return false }
            return place == .topPicture ? RemediaTeasers.inHeroRotation : RemediaTeasers.inBackdrop
        }
        // A season's or an episode's page: the theme player's own lookup, one theme video that loops.
        guard place != .themeLoop else { return ThemeBackdrop(systemAllows: allows) }
        let backdrop = ThemeBackdrop(resolve: { [weak self] title in try await self?.first(of: title) }, systemAllows: allows)
        backdrop.remediaClip = { [weak self] looper in self?.handed(looper) }
        return backdrop
    }()

    /// The page stays on its title: true once a clip's picture shows and moves, false once the title's
    /// last clip is over or its clip is let go.
    @Published private(set) var holds = false
    /// Whether the clips have their sound, which only a press switches on. Off at every start, off once
    /// the place leaves the screen, and behind a title's page off at every visit.
    @Published private(set) var sound = false {
        didSet { backdrop.remediaSound = sound }
    }
    /// Counts a top picture's titles whose clips have all played: the picture moves on.
    @Published private(set) var finished = 0

    /// The sound button: in a top picture while a clip holds the picture and for as long as sound is
    /// on; behind a title's page while a clip plays.
    var showsSoundButton: Bool {
        switch place {
        case .topPicture: holds || sound
        case .titlePage: holds
        case .themeLoop: false
        }
    }

    private var playing: RemediaHeroClip?
    private var later: [RemediaHeroClip] = []
    private var next: Task<RemediaClipPlan.Found?, Never>?
    private var clip = 0
    private var ended = false
    private var looper: AVPlayerLooper?
    private var clock: Task<Void, Never>?
    private var observers: [NSKeyValueObservation] = []

    /// Every preview alive, told at once when the player opens or closes.
    private static let live = NSHashTable<VisionClipPreview>.weakObjects()

    init(place: Place) {
        self.place = place
        Self.live.add(self)
    }

    /// What follows the app's player, kept for the app's life.
    static var following: AnyCancellable?

    /// The app's player and multiview grid, and Who's Watching: no clip plays while any is up, and the
    /// server is asked for none. Who's Watching over a place is moving away from it, as on the Apple TV.
    static func follow(_ playback: VisionPlaybackController, _ multiview: VisionMultiview, _ gate: VisionProfileGate? = nil) {
        playerIsOpen = { [weak playback, weak multiview, weak gate] in
            playback?.session != nil || playback?.isPreparing == true || multiview?.tiles.isEmpty == false
                || gate?.isUp == true
        }
        // A published value is sent before it is set: each hops to the main queue first, so the value
        // is read once it has been set.
        let asking = gate?.$screen.receive(on: DispatchQueue.main).map { _ in () }.eraseToAnyPublisher()
            ?? Empty().eraseToAnyPublisher()
        following = Publishers.Merge4(
            playback.$isPreparing.receive(on: DispatchQueue.main).map { _ in () },
            playback.$session.receive(on: DispatchQueue.main).map { _ in () },
            multiview.$tiles.receive(on: DispatchQueue.main).map { _ in () },
            asking)
            .sink { _ in playerChanged() }
    }

    /// The player, the cinema, a grid or Who's Watching has opened or closed: every preview asks again
    /// now, not at its backdrop's next poll, and a clip that plays goes quiet at once rather than as its
    /// picture fades, with its sound switched off.
    static func playerChanged() {
        let open = playerIsOpen()
        for preview in live.allObjects {
            if open { preview.movedAway() }
            preview.refresh()
        }
    }

    /// A title's own page: a season's or an episode's loops its theme video, any other plays its clips.
    static func place(for kind: MediaKind) -> Place {
        kind == .season || kind == .episode ? .themeLoop : .titlePage
    }

    deinit {
        clock?.cancel()
        next?.cancel()
    }

    /// The title the place shows, and whether it is on screen in a window in front. Off screen nothing
    /// plays, and sound goes off.
    func show(_ title: MediaItemRef?, onScreen: Bool) {
        backdrop.item = title
        backdrop.isActive = onScreen
        if !onScreen { sound = false }
    }

    /// Asks again whether a clip may play: the player opened or closed.
    func refresh() { backdrop.refresh() }

    /// A press of the sound button: the clip that plays is switched at once, and the clips after it
    /// start the same way. Behind a title's page a press with no clip switches nothing.
    func soundPressed() {
        if place == .titlePage, backdrop.layer.player == nil { return }
        sound.toggle()
        backdrop.layer.player?.isMuted = !sound
    }

    /// Moved away from a title's page whose clip plays on (its title has left the screen): muted here and
    /// now, and whatever plays there next starts muted.
    func movedAway() {
        sound = false
        backdrop.layer.player?.isMuted = true
    }

    /// The theme player's lookup for the title it now wants: the title's first clip, once the title has
    /// been rested on. A title's own page asks as it opens, and only a trailer waits out the rest.
    private func first(of title: MediaItemRef) async throws -> URL? {
        let opened = ContinuousClock.now
        if place == .titlePage { sound = false }
        if place == .topPicture { try await Task.sleep(for: Self.rest) }
        let clips = RemediaClipPlan.order(try await Self.clips(title, place), onTitlePage: place == .titlePage,
                                          shuffled: Self.shuffled)
        let found = await RemediaClipPlan.playable(clips, address: Self.address)
        if place == .titlePage, found?.clip.kind == .trailer {
            try await Task.sleep(until: opened + Self.rest, clock: .continuous)
        }
        guard !Task.isCancelled else { return nil }
        (playing, later) = (found?.clip, found?.later ?? [])
        return found?.url
    }

    /// The theme player has handed its player a clip, or (nil) has let its clip go.
    private func handed(_ looper: AVPlayerLooper?) {
        clock?.cancel()
        next?.cancel()
        observers = []
        (clock, next, ended) = (nil, nil, false)
        self.looper = looper
        clip += 1
        guard let looper else {
            if place == .titlePage { sound = false }
            holds = false
            return
        }
        let clip = clip
        next = Task { [later] in await RemediaClipPlan.playable(later, address: Self.address) }
        let end = RemediaClipPlan.end(of: playing, cut: Self.cut)
        clock = Task { [weak self] in
            var moved = (at: -1.0, since: ContinuousClock.now), begun = false
            while (try? await Task.sleep(for: .milliseconds(100))) != nil {
                guard let self, !Task.isCancelled, let player = self.backdrop.layer.player else { continue }
                let time = player.currentTime().seconds
                let length = player.currentItem?.duration.seconds ?? .nan
                if time >= min(length.isFinite ? length : .infinity, end) - Self.lead { self.played(clip) }
                // A clip plays once: once it moves, nothing is made ready for it to come round.
                if !begun, time > 0 { self.looper?.disableLooping() }
                begun = begun || time > 0
                if begun, !self.ended, self.backdrop.layer.isReadyForDisplay { self.holds = true }
                // A picture that stands still ends the visit on the picture. Behind a title's page a
                // trailer that stands still gives way to the theme video.
                if time.isFinite && time != moved.at {
                    moved = (time, .now)
                } else if ContinuousClock.now - moved.since > (begun ? Self.still : Self.start) {
                    if self.place == .titlePage, !self.ended { self.played(clip) } else { self.backdrop.remediaPlay(nil) }
                }
            }
        }
        // A clip whose end the clock does not see gives way once it has played to its end.
        observers = [looper.observe(\.loopCount, options: [.new]) { @Sendable [weak self] looper, _ in
            let over = looper.loopCount > 0
            Task { @MainActor in if over { self?.played(clip) } }
        }]
    }

    /// The clip in hand has played once, or a trailer has reached its cut: the title's next clip takes
    /// its place, and after the last one a top picture moves on.
    private func played(_ clip: Int) {
        guard clip == self.clip, !ended, let next else { return }
        ended = true
        Task { [weak self] in
            let found = await next.value
            guard let self, clip == self.clip else { return }
            if let found {
                (playing, later) = (found.clip, found.later)
                clock?.cancel()
                backdrop.remediaPlay(found.url)
            } else if backdrop.remediaPlay(nil) {
                holds = false
                if place == .topPicture { finished += 1 }
            }
        }
    }
}

/// Where a place's clips show, over its picture. Until a clip has a picture it shows nothing; a clip
/// dissolves in, and out again before it is let go, with its sound stepped down with it.
struct VisionClipView: UIViewRepresentable {
    static let fade: TimeInterval = 0.35
    let backdrop: ThemeBackdrop

    func makeUIView(context: Context) -> Host { Host(backdrop) }
    func updateUIView(_ view: Host, context: Context) {}

    final class Host: UIView {
        let backdrop: ThemeBackdrop

        init(_ backdrop: ThemeBackdrop) {
            self.backdrop = backdrop
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            clipsToBounds = true
            alpha = 0
            layer.addSublayer(backdrop.layer)
            backdrop.layer.actions = ["opacity": Fade(self)]
            backdrop.remediaFadesOut = { [weak self] end in self?.leave(then: end) ?? false }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            backdrop.layer.frame = bounds
            CATransaction.commit()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            backdrop.refresh()
        }

        /// The theme player is about to let its clip go: a picture on screen fades out first, and `end`
        /// lets the clip go once it has. A picture nobody can see has no dissolve to wait for.
        func leave(then end: @escaping @MainActor () -> Void) -> Bool {
            guard alpha > 0, window != nil, UIApplication.shared.applicationState == .active,
                  !UIAccessibility.isReduceMotionEnabled else { return false }
            // ponytail: six steps, not sample-accurate; an audio mix on the player's item if the steps are heard.
            if let player = backdrop.layer.player, !player.isMuted, player.volume > 0 {
                let clock = ContinuousClock(), start = clock.now, full = player.volume
                Task { @MainActor in
                    for step in 1...6 {
                        try? await Task.sleep(until: start + .seconds(VisionClipView.fade * Double(step) / 7), clock: clock)
                        player.volume = full * Float(6 - step) / 6
                    }
                }
            }
            UIView.animate(withDuration: VisionClipView.fade, delay: 0, options: .curveEaseOut,
                           animations: { self.alpha = 0 }, completion: { _ in end() })
            return true
        }
    }

    /// What the clip's layer does when the theme player sets its opacity: 1 at a clip's first picture,
    /// 0 when it is let go. The host view makes the motion.
    private final class Fade: NSObject, CAAction {
        private weak var view: UIView?
        init(_ view: UIView) { self.view = view }

        nonisolated func run(forKey event: String, object anObject: Any, arguments dict: [AnyHashable: Any]?) {
            let shows = ((anObject as? CALayer)?.opacity ?? 0) > 0
            MainActor.assumeIsolated {
                guard let view else { return }
                if shows {
                    UIView.animate(withDuration: VisionClipView.fade, delay: 0, options: .curveEaseOut) { view.alpha = 1 }
                } else {
                    view.layer.removeAnimation(forKey: "opacity")
                    UIView.performWithoutAnimation { view.alpha = 0 }
                }
            }
        }
    }
}

/// The round sound button beside a place's buttons: says whether its clips have their sound.
struct VisionSoundButton: View {
    let on: Bool
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            Image(systemName: on ? "speaker.wave.2.fill" : "speaker.slash.fill")
        }
        .buttonBorderShape(.circle)
        .accessibilityLabel(Text("Sound"))
        .accessibilityValue(on ? Text("On") : Text("Off"))
    }
}
