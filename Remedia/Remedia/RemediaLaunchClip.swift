// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLaunchClip.swift
//  Remedia
//
//  Remedia's brand film, played once over the app's first five seconds: a splash screen for a
//  fresh start of the app.
//
//  It plays in a window of its own, above everything, that can never be the key window. The
//  app's own window keeps key and focus and loads beneath the clip exactly as it does without
//  it, so the clip waits for nothing, nothing waits for the clip, and when its window has gone
//  focus is where the app put it.
//

import AVFoundation
import UIKit

@MainActor
final class RemediaLaunchClip {
    /// The clip armed for this start of the app. A test run has none.
    static var current: RemediaLaunchClip?

    /// Whether the clip still plays: from its window going up until its picture and its sound have
    /// gone. Whatever else would start a player waits for that (`RemediaHeroPreview`).
    static var isPlaying: Bool { current?.player != nil }
    /// Posted when a clip that went up has gone, so what waited for it can go on.
    static let gone = Notification.Name("RemediaLaunchClipGone")

    /// The key the Settings switch is kept under. The Apple TV's own: no part of iCloud.
    nonisolated static let switchKey = "remediaLaunchFilm"
    /// Whether the clip plays as the app starts: Settings, Appearance, Startup Video. On until
    /// switched off.
    static var isSwitchedOn: Bool {
        get { UserDefaults.standard.object(forKey: switchKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: switchKey) }
    }

    /// Where the clip's log line goes. A test reads it here.
    static var note: (String) -> Void = { DiagLog.notice(.launch, $0) }

    /// How a clip ran, for its log line.
    nonisolated static func ran(film: TimeInterval, in wall: TimeInterval, zoomLate: TimeInterval?, routeChanges: Int) -> String {
        String(format: ": %.1f s of film in %.1f s", film.isFinite ? film : 0, wall)
            + (zoomLate.flatMap { $0.isFinite ? String(format: ", zoom %.2f s late", $0) : nil } ?? "")
            + (routeChanges > 0 ? ", sound route changes: \(routeChanges)" : "")
    }

    /// Why a clip is over.
    enum End: String {
        /// The film ran to its end.
        case played
        /// A button of the remote was pressed.
        case pressed
        /// The start asked for a title: a Top Shelf card, a link, Siri.
        case title
        /// The app was left.
        case left
        /// The film is missing or would not play.
        case failed
        /// The film had not ended by `limit`.
        case late
        /// Reduce Motion is on.
        case still
    }

    /// The film is five seconds. One that has not ended this long after it was told to play is
    /// ended there, so a player that stalls cannot keep the app covered. The two seconds over are
    /// for a player that is slow to begin: a limit that cuts the film's end is worse than one
    /// that lets a stall last a second longer.
    static let limit: TimeInterval = 7

    /// The assembled R, during the final note's fade. These coordinates are measured in
    /// both bundled copies of the film, not in the screen: the triangle sits above its center.
    static let zoomStart = CMTime(seconds: 4.25, preferredTimescale: 600)
    static let triangleCenter = CGPoint(x: 0.4846, y: 0.4227)
    static let zoomScale: CGFloat = 18

    /// The film's background, visible around the R. The launch screen tvOS shows
    /// before the app's first frame is the same colour (`UILaunchScreen` in Info.plist).
    private static let ground = UIColor(resource: .remediaLaunchGround)

    /// The film as it was made, for a 4K screen, and a 1080p copy for any other: an Apple TV
    /// HD cannot be relied on to play 4K.
    static func file(forScale scale: CGFloat) -> URL? {
        Bundle.main.url(forResource: scale > 1 ? "RemediaLaunchClip-2160" : "RemediaLaunchClip-1080", withExtension: "mp4")
    }

    /// What a start of the app plays, going by its environment: nil for no clip, else whether
    /// the clip has its sound. The app a test run starts has none. On an Apple TV the clip
    /// always has its sound.
    static func asked(by environment: [String: String], switchedOn: Bool = isSwitchedOn) -> Bool? {
        guard switchedOn, environment["XCTestConfigurationFilePath"] == nil else { return nil }
        #if targetEnvironment(simulator)
        // A simulator plays through the Mac's speakers, so there the clip is silent unless the
        // start asks for its sound: REMEDIA_LAUNCH_CLIP=sound. =off plays no clip.
        switch environment["REMEDIA_LAUNCH_CLIP"] {
        case "off": return nil
        case "sound": return true
        default: return false
        }
        #else
        return true
        #endif
    }

    /// Called once, as the app starts. The clip goes up with the app's first window.
    static func arm(in environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard let sound = asked(by: environment) else { return }
        let clip = RemediaLaunchClip(sound: sound)
        current = clip
        clip.firstWindow = NotificationCenter.default.addObserver(
            forName: UIWindow.didBecomeVisibleNotification, object: nil, queue: nil
        ) { note in
            let window = note.object as? UIWindow
            MainActor.assumeIsolated { if let window { clip.appear(over: window) } }
        }
    }

    /// A start that asks for a title does not wait behind the clip: it ends it, or keeps it
    /// from starting.
    static func titleAskedFor() { current?.end(.title) }

    /// Whether the clip keeps this event from the app. Asked where the Menu interceptor
    /// (`MenuPressInterceptor`) sees every press before the app does.
    static func withholds(_ event: UIEvent) -> Bool { current?.takes(event) ?? false }

    private let sound: Bool
    private let reduceMotion: () -> Bool
    private let file: (CGFloat) -> URL?
    private let limit: TimeInterval
    private let soundElsewhere: @Sendable () -> Bool

    /// Why it is over, once it is.
    private(set) var ended: End?
    /// The window it plays in, while it is on screen.
    private(set) var screen: UIWindow?
    private(set) var player: AVPlayer? {
        didSet { if player == nil, oldValue != nil { NotificationCenter.default.post(name: Self.gone, object: nil) } }
    }
    /// On screen and not yet over: the remote is the clip's.
    var isUp: Bool { screen != nil && ended == nil }

    private var firstWindow: NSObjectProtocol?
    private var watching: [NSObjectProtocol] = []
    private var failure: NSKeyValueObservation?
    private var zoomObserver: Any?
    private var picture: AVPlayerLayer?
    private var isZooming = false
    private var started = false
    private var deadline: Task<Void, Never>?
    private var wentUp = Date()
    /// Something else was playing, so the audio session was set to mix with it.
    private var mixes = false
    /// When the film was told to play. The log's line sets the film's own time beside the time
    /// since then: a film that stalled has played less of itself than the clock has run.
    private var toldToPlay: Date?
    /// How far past its cue the film was when the zoom began: the cue is handed over on the main
    /// queue, so a busy main queue shows here.
    private var zoomLate: TimeInterval?
    /// How often the sound's route changed while the clip was up. A change can break the sound.
    private var routeChanges = 0
    /// The presses that began while the clip was up.
    private let held = NSHashTable<UIPress>.weakObjects()

    init(sound: Bool = true,
         reduceMotion: @escaping () -> Bool = { UIAccessibility.isReduceMotionEnabled },
         file: @escaping (CGFloat) -> URL? = { RemediaLaunchClip.file(forScale: $0) },
         limit: TimeInterval = RemediaLaunchClip.limit,
         soundElsewhere: @escaping @Sendable () -> Bool = { AVAudioSession.sharedInstance().isOtherAudioPlaying }) {
        self.sound = sound
        self.reduceMotion = reduceMotion
        self.file = file
        self.limit = limit
        self.soundElsewhere = soundElsewhere
    }

    /// The app's first window is on screen. The clip goes up over it in the same pass, so the
    /// first frame the app shows is the clip's.
    func appear(over window: UIWindow) {
        // Once only. The zoom takes the cover down a moment before the film's end, and a window
        // that comes on screen in that moment (Who's Watching, the system's keyboard) is not the
        // app's first: a cover put up over it would stay up after the film had ended.
        guard ended == nil, screen == nil, !started, !(window is Screen), let scene = window.windowScene else { return }
        guard !reduceMotion() else { return end(.still) }
        guard let url = file(scene.screen.scale) else { return end(.failed) }
        // Where a press is held back, see `withholds`. Home installs it too, later.
        MenuPressInterceptor.install(in: window)

        let film = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: film)
        player.isMuted = !sound
        let picture = AVPlayerLayer(player: player)
        picture.videoGravity = .resizeAspectFill

        let screen = Screen(windowScene: scene)
        screen.windowLevel = .alert + 1
        screen.backgroundColor = Self.ground
        screen.isUserInteractionEnabled = false
        screen.rootViewController = UIViewController()
        picture.frame = screen.bounds
        screen.rootViewController?.view.layer.addSublayer(picture)
        screen.isHidden = false
        self.screen = screen
        self.player = player
        self.picture = picture
        wentUp = Date()

        // Follow the film's clock, so a slow decoder never zooms an empty first frame.
        zoomObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: Self.zoomStart)], queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.beginZoom() }
        }

        let center = NotificationCenter.default
        func when(_ name: Notification.Name, of object: Any?, _ act: @escaping @MainActor (RemediaLaunchClip) -> Void) {
            watching.append(center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { act(self) } }
            })
        }
        when(AVPlayerItem.didPlayToEndTimeNotification, of: film) { $0.end(.played) }
        when(AVPlayerItem.failedToPlayToEndTimeNotification, of: film) { $0.end(.failed) }
        when(UIApplication.willResignActiveNotification, of: nil) { $0.end(.left) }
        when(UIApplication.didBecomeActiveNotification, of: nil) { $0.start() }
        when(AVAudioSession.routeChangeNotification, of: nil) { $0.routeChanges += 1 }
        failure = film.observe(\.status) { @Sendable [weak self] film, _ in
            guard film.status == .failed else { return }
            Task { @MainActor in self?.end(.failed) }
        }
        start()
    }

    /// The film starts once the app is in front, and its sound is set to mix if anything else is
    /// playing. The limit counts from here, where the film is told to play: the wait before it
    /// is not the film's.
    private func start() {
        guard isUp, !started, UIApplication.shared.applicationState == .active else { return }
        started = true
        Self.mixing(when: soundElsewhere) { [weak self] mixes in
            guard let self, self.isUp else { return }
            self.mixes = mixes
            self.toldToPlay = Date()
            self.player?.play()
            self.deadline = Task { [weak self, limit] in
                try? await Task.sleep(for: .seconds(limit))
                if !Task.isCancelled { self?.end(.late) }
            }
        }
    }

    /// Push through the triangle while the entire window dissolves into the live app beneath.
    /// The video and its soundtrack keep playing to their end; nothing is decoded or redrawn
    /// per frame on the main thread. The zoom and fade finish before playback ends.
    func beginZoom() {
        guard isUp, !isZooming, let screen, let picture else { return }
        guard !reduceMotion() else { return end(.still) }
        let bounds = picture.bounds
        let video = picture.videoRect
        guard bounds.width > 0, bounds.height > 0, !video.isEmpty else { return }
        isZooming = true
        zoomLate = (player?.currentTime().seconds).map { $0 - Self.zoomStart.seconds }

        let focalPoint = CGPoint(x: video.minX + video.width * Self.triangleCenter.x,
                                 y: video.minY + video.height * Self.triangleCenter.y)
        let start = picture.convert(focalPoint, to: picture.superlayer)
        let center = CGPoint(x: screen.bounds.midX, y: screen.bounds.midY)
        // Moving both the anchor and position leaves the opening frame exactly in place.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.anchorPoint = CGPoint(x: (focalPoint.x - bounds.minX) / bounds.width,
                                      y: (focalPoint.y - bounds.minY) / bounds.height)
        picture.position = start

        let zoom = CABasicAnimation(keyPath: "transform.scale")
        zoom.fromValue = 1
        zoom.toValue = Self.zoomScale
        zoom.duration = RemediaMotion.launchZoom
        zoom.timingFunction = CAMediaTimingFunction(name: .easeIn)
        let aim = CABasicAnimation(keyPath: "position")
        aim.fromValue = NSValue(cgPoint: start)
        aim.toValue = NSValue(cgPoint: center)
        aim.duration = zoom.duration
        aim.timingFunction = zoom.timingFunction
        picture.transform = CATransform3DMakeScale(Self.zoomScale, Self.zoomScale, 1)
        picture.position = center
        picture.add(zoom, forKey: "launchZoom")
        picture.add(aim, forKey: "launchAim")
        CATransaction.commit()

        UIView.animate(withDuration: RemediaMotion.launchZoom - RemediaMotion.launchRevealDelay,
                       delay: RemediaMotion.launchRevealDelay,
                       options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState]) {
            screen.alpha = 0
        } completion: { [weak self] finished in
            // Release the remote with the visible cover, even if playback has stalled.
            // Keep the player until EOF so the soundtrack can finish naturally.
            if finished { self?.removeScreen() }
        }
    }

    private func removeScreen() {
        screen?.isHidden = true
        screen = nil
        picture = nil
    }

    /// Ends the clip. A normal ending has already revealed Home; early exits and a missing
    /// boundary callback keep the quick skip and the original fade as fallbacks.
    func end(_ why: End) {
        guard ended == nil else { return }
        let wasUp = screen != nil || started
        ended = why
        let center = NotificationCenter.default
        ([firstWindow].compactMap { $0 } + watching).forEach(center.removeObserver)
        firstWindow = nil
        watching = []
        failure = nil
        if let zoomObserver { player?.removeTimeObserver(zoomObserver) }
        zoomObserver = nil
        deadline?.cancel()
        let ran = toldToPlay.map {
            Self.ran(film: player?.currentTime().seconds ?? 0, in: Date().timeIntervalSince($0), zoomLate: zoomLate, routeChanges: routeChanges)
        }
        Self.note("Launch clip \(why.rawValue)" + (wasUp ? String(format: " after %.1f s", Date().timeIntervalSince(wentUp)) : "")
                  + (ran ?? "") + (mixes ? ", mixed with what was playing" : ""))
        player?.pause()
        guard let screen else { player = nil; return }
        let leave = { [self] in
            removeScreen()
            self.player = nil
        }
        switch why {
        case .left: leave()
        case .played where isZooming:
            // A busy launch can deliver the cue late. Let the actual fade completion remove
            // the cover rather than cutting off a zoom that is still visibly in progress.
            player = nil
        case .played: RemediaMotion.animate(RemediaMotion.settle, { screen.alpha = 0 }, done: leave)
        default:
            // The zoom's own fade has set the cover's alpha to its end already. A fade to nothing
            // would then have nothing to animate, and the cover would go in one frame: fade from
            // what is on screen instead.
            if isZooming, let seen = screen.layer.presentation()?.opacity {
                screen.layer.removeAnimation(forKey: "opacity")
                screen.alpha = CGFloat(seen)
            }
            RemediaMotion.animate(RemediaMotion.quick, { screen.alpha = 0 }, done: leave)
        }
    }

    /// Whether this event is the clip's. While the clip is up every press is, and the first to
    /// begin ends it. A press that began then stays the clip's until it is released, which is
    /// after the clip has gone: the app never sees half a press. A touch on the remote's surface
    /// is never held back, so a swipe moves focus in the app beneath the clip, as it would
    /// without it.
    func takes(_ event: UIEvent) -> Bool {
        guard let presses = (event as? UIPressesEvent)?.allPresses, !presses.isEmpty else { return false }
        guard isUp else {
            let ours = presses.contains { held.contains($0) }
            for press in presses where press.phase == .ended || press.phase == .cancelled { held.remove(press) }
            return ours
        }
        let began = presses.filter { $0.phase == .began }
        began.forEach { held.add($0) }
        if !began.isEmpty { end(.pressed) }
        return true
    }

    /// The clip's window. It cannot be the key window: the app's own stays key, with its focus.
    private final class Screen: UIWindow {
        override var canBecomeKey: Bool { false }
    }

    /// An app's audio session starts in a category that stops whatever else is playing on the
    /// Apple TV as soon as the app makes a sound. When something is playing, the session is set
    /// to mix with it first, and left so: the player's engine declares its own category at its
    /// first load. When nothing is, which is nearly every start, the session is not touched.
    /// Asked and set off the main thread: each is a round trip to the system.
    nonisolated static func mixing(when soundElsewhere: @escaping @Sendable () -> Bool,
                                           then play: @escaping @MainActor (_ mixes: Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let session = AVAudioSession.sharedInstance()
            let mixes = session.category == .soloAmbient && soundElsewhere()
            if mixes { try? session.setCategory(.ambient, mode: .default, options: []) }
            DispatchQueue.main.async { MainActor.assumeIsolated { play(mixes) } }
        }
    }
}
