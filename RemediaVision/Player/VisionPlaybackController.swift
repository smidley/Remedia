// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import UIKit

/// Where a title plays: a window in the room, or the dark cinema around it.
enum VisionWatchMode: Equatable {
    case window
    case cinema
}

/// How the cinema holds the picture. `attachment` puts the engine's own view on the cinema's
/// screen. `windowInDarkSpace` keeps the player window and opens the dark space around it: windows
/// stay visible in full immersion, and the engine stays bound to the same view.
enum VisionCinemaFallback: Equatable {
    case attachment
    case windowInDarkSpace
}

/// A title's route: the file through the engine (`aether`), or the server's conversion (`hls`)
/// when it offers no direct play or the file failed to start. Both play through the engine's view.
enum VisionPlaybackRoute: Equatable {
    case aether
    case hls

    init(plan: StreamPlan) { self = plan == .original ? .aether : .hls }
}

/// A scene the player opens or closes; `id` is the scene's id in `RemediaVisionApp`.
enum VisionScene: String, Hashable, CaseIterable {
    case browse = "main"
    case player
    case cinema

    var id: String { rawValue }
    /// The player window's one value: opening it again finds the window that is up.
    static let playerWindowValue = "playing"
}

/// The card at a title's end, the same in the window and the cinema.
enum VisionEndCard: Equatable {
    case upNext(title: String, countdown: Int?)
    case alsoLike(title: String, why: String?)

    /// Up Next near the end of a title with a next one (counting down, or waiting for a press),
    /// unless it was dismissed; You May Also Like once a title with nothing next has a pick.
    static func card(next: TitleMetadata?, countdown: Int?, dismissed: Bool, nearEnd: Bool,
                     alsoLike: RemediaAlsoLike.Pick?) -> VisionEndCard? {
        if let next {
            guard !dismissed, countdown != nil || nearEnd else { return nil }
            return .upNext(title: next.displayTitle, countdown: countdown)
        }
        return alsoLike.map { .alsoLike(title: $0.title.title, why: $0.why) }
    }
}

/// What the controller needs of a session: a title (`VisionPlayback`) or a channel (`VisionLivePlayback`).
@MainActor
protocol VisionPlaybackSession: AnyObject {
    var route: VisionPlaybackRoute { get }
    var endCard: VisionEndCard? { get }
    var changes: AnyPublisher<Void, Never> { get }
    /// Called when the session has nothing left to show.
    var onFinished: (() -> Void)? { get set }
    func bind(surface: UIView)
    func unbind(surface: UIView)
    func begin() async
    func pause()
    func end()

    /// What the system's Now Playing card shows; nil shows nothing.
    var nowPlaying: VisionNowPlaying.State? { get }
    /// Fires when `nowPlaying` may have changed: play, pause, a seek, a new title or programme.
    var nowPlayingChanges: AnyPublisher<Void, Never> { get }
    func play()
    func togglePlayPause()
    func skip(by seconds: Double)
    /// Moves a title to a point of its timeline; a channel has no timeline the card can move.
    func seekPosition(to seconds: Double)
    /// Tunes the channel `offset` places along the lineup; a title has none.
    func zapChannel(by offset: Int)
    /// The channel a Live TV session plays; nil for a title.
    var liveChannel: UnifiedChannel? { get }
}

/// A session with nothing for the card does nothing for its commands.
extension VisionPlaybackSession {
    var nowPlaying: VisionNowPlaying.State? { nil }
    var nowPlayingChanges: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    func play() {}
    func togglePlayPause() {}
    func skip(by seconds: Double) {}
    func seekPosition(to seconds: Double) {}
    func zapChannel(by offset: Int) {}
    var liveChannel: UnifiedChannel? { nil }
}

extension VisionPlayback: VisionPlaybackSession {
    var changes: AnyPublisher<Void, Never> { objectWillChange.map { _ in () }.eraseToAnyPublisher() }
}

/// The one player: one session and one engine at a time, shown in the player window or the cinema.
/// A mode switch binds the engine to the other mode's view and never loads the title again. The
/// scenes follow `wantedScenes`, which views carry out (`VisionSceneDirector`), so this class has
/// no scene code of its own.
@MainActor
final class VisionPlaybackController: ObservableObject {
    @Published private(set) var mode: VisionWatchMode = .window
    @Published private(set) var session: (any VisionPlaybackSession)?
    /// A channel whose player window was closed, still playing in the Guide's corner (Keep Playing in
    /// Guide, the Apple TV's setting and key). It is the same session and engine: choosing it, or its
    /// row in the Guide, brings it back to the player window with no new tune. Never beside `session`.
    @Published private(set) var corner: (any VisionPlaybackSession)?
    /// True while a play is preparing; a second request in that window is ignored.
    @Published private(set) var isPreparing = false
    /// Shown in an alert when playback fails to start.
    @Published var playbackError: String?
    @Published var cinemaFallback: VisionCinemaFallback = .attachment {
        didSet { rebind() }
    }

    /// Told when a watch state changes, so open pages repaint; the app sets it.
    weak var app: AppSession?
    /// The multiview grid, closed when the player starts so one picture has the sound; the app sets it.
    weak var multiview: VisionMultiview?

    typealias Prepare = @MainActor (MediaItem, Bool) async throws -> PreparedPlayback
    private let prepareOverride: Prepare?
    private let makeSessionOverride: ((PreparedPlayback) -> any VisionPlaybackSession)?
    private let makeSurface: @MainActor () -> UIView
    /// Where a film's collections are asked: its own server. A test hands its stand-in.
    var collectionProvider: (MediaItemRef) -> (any MediaProvider)? = { MediaProviderRegistry.shared.provider(for: $0.providerID) }
    /// The window's and the cinema's render surfaces, kept for the app's life.
    private var surfaces: [VisionWatchMode: UIView] = [:]
    private var boundSurface: UIView?
    private var beginTask: Task<Void, Never>?
    /// The play that is preparing, and which one it is: a close drops it, so a preparation that
    /// ends later never starts under whoever is watching then.
    private var playTask: Task<Void, Never>?
    private var playCount = 0
    private var cancellables = Set<AnyCancellable>()
    /// The system's Now Playing card and remote commands, for the session that plays.
    private let nowPlaying = VisionNowPlaying()
    /// The scenes the director has asked for, so a change opens and dismisses only the difference.
    private var requestedScenes: Set<VisionScene> = [.browse]
    /// The scenes that are up, as their roots report them.
    private var shownScenes: Set<VisionScene> = []

    init(prepare: Prepare? = nil, makeSession: ((PreparedPlayback) -> any VisionPlaybackSession)? = nil,
         makeSurface: @escaping @MainActor () -> UIView = AetherPlayer.makeRenderSurface) {
        prepareOverride = prepare
        makeSessionOverride = makeSession
        self.makeSurface = makeSurface
    }

    var route: VisionPlaybackRoute? { session?.route }
    var endCard: VisionEndCard? { session?.endCard }
    var title: VisionPlayback? { session as? VisionPlayback }
    var channel: VisionLivePlayback? { session as? VisionLivePlayback }
    /// The channel that plays, in the player or in the Guide's corner: the one the Guide marks.
    var playingChannel: UnifiedChannel? { (session ?? corner)?.liveChannel }

    /// Keep Playing in Guide, on unless switched off, on the Apple TV's key.
    static let keepPlayingInGuideKey = "liveTVKeepPlayingInGuide"
    /// The view the corner player is drawn on, kept for the app's life.
    private(set) lazy var cornerSurface: UIView = makeSurface()

    /// The view the window, or the cinema's screen, hosts.
    func surface(for mode: VisionWatchMode) -> UIView {
        let key: VisionWatchMode = mode == .cinema && cinemaFallback == .attachment ? .cinema : .window
        if let surface = surfaces[key] { return surface }
        let surface = makeSurface()
        surfaces[key] = surface
        return surface
    }

    // MARK: - Caller API

    /// Plays a title from any server: a show or season plays the episode Play means. A `queue` (a playlist, a collection's films) carries on after the title. It opens in
    /// the window unless the cinema is up. A second call while one prepares is ignored.
    @discardableResult
    func play(_ item: MediaItem, fromBeginning: Bool = false, sourceID: String? = nil, startOffset: TimeInterval? = nil,
              queue: PlayQueue<PlaylistEntry>? = nil) -> Task<Void, Never>? {
        guard !isPreparing else { return nil }
        isPreparing = true
        playCount += 1
        let count = playCount
        let task = Task {
            defer {
                if count == playCount {
                    isPreparing = false
                    playTask = nil
                }
            }
            // A film of a collection starts with that collection's films as its list, found beside the
            // stream and waited for a moment at most, as on the Apple TV.
            let finding = collectionProvider(item.ref).map {
                RemediaCollectionQueue.finding(startingAt: item, given: queue, provider: $0)
            }
            do {
                var prepared = try await prepare(item, fromBeginning, sourceID, startOffset, queue)
                let list = if let finding { await RemediaCollectionQueue.settled(finding) } else { queue }
                guard count == playCount, !Task.isCancelled else { return }
                if queue == nil, let list { prepared = Self.prepared(prepared, playing: list) }
                let made = makeSession(prepared)
                if let title = made as? VisionPlayback, let list {
                    title.queueName = RemediaCollectionQueue.railName(of: list)
                    title.queueItems = list.entries.map(\.item)
                    title.upNextAsks = RemediaCollectionQueue.asks(list)
                }
                start(made)
            } catch is CancellationError {
            } catch {
                guard count == playCount else { return }
                playbackError = PlaybackFailure.message(for: error)
            }
        }
        playTask = task
        return task
    }

    /// A remote command for the session that plays; a channel takes no position.
    func handle(_ command: VisionRemoteCommand) {
        guard let session = session ?? corner else { return }
        switch command {
        case .play: session.play()
        case .pause: session.pause()
        case .togglePlayPause: session.togglePlayPause()
        case .skip(let seconds): session.skip(by: seconds)
        case .channel(let offset): session.zapChannel(by: offset)
        case .seek(let seconds):
            guard session.nowPlaying?.item.isLive != true else { return }
            session.seekPosition(to: seconds)
        }
    }

    func playLive(_ channel: UnifiedChannel) {
        // A title still preparing is dropped: it would replace the channel when it lands.
        playCount += 1
        playTask?.cancel()
        playTask = nil
        isPreparing = false
        // The corner's channel comes back as it is, with no new tune. Any other channel replaces it.
        if let corner, corner.liveChannel?.id == channel.id {
            self.corner = nil
            corner.unbind(surface: cornerSurface)
            session = corner
            rebind()
            return
        }
        start(VisionLivePlayback(channel: channel))
    }

    /// In your room or Away, in one press, keeping the time and the paused state.
    func switchMode() {
        guard session != nil else { return }
        mode = mode == .window ? .cinema : .window
        rebind()
    }

    /// Ends playback, and a play still preparing, and brings the browse window back.
    func close() {
        playCount += 1
        playTask?.cancel()
        playTask = nil
        isPreparing = false
        endCorner()
        end()
        mode = .window
    }

    /// Whether the Live TV Guide is on screen: a channel goes on in its corner only then.
    private(set) var guideIsShowing = false

    /// The Guide came on screen, or left it (another tab, a page over it): leaving ends the corner.
    func guide(showing: Bool) {
        guideIsShowing = showing
        if !showing { endCorner() }
    }

    /// Ends the channel playing in the Guide's corner: leaving the Guide, or the app, ends it, as on
    /// the Apple TV, where its tune would expire.
    func endCorner() {
        guard let corner else { return }
        corner.unbind(surface: cornerSurface)
        corner.end()
        self.corner = nil
        cancellables.removeAll()
        nowPlaying.stop()
    }

    /// The player window of a channel closed: with Keep Playing in Guide on, the channel goes on in
    /// the Guide's corner, with its sound, instead of ending. Only from the window: the cinema has no
    /// Guide beside it.
    private func keepPlayingInGuide() -> Bool {
        // Only into a Guide that is on screen: one off screen would play on unseen.
        guard guideIsShowing, mode == .window, let session, session.liveChannel != nil,
              UserDefaults.standard.object(forKey: Self.keepPlayingInGuideKey) as? Bool ?? true else { return false }
        playCount += 1
        playTask?.cancel()
        playTask = nil
        isPreparing = false
        if let boundSurface { session.unbind(surface: boundSurface) }
        boundSurface = nil
        session.bind(surface: cornerSurface)
        self.session = nil
        corner = session
        return true
    }

    // MARK: - Scenes

    /// The scenes that should be open: the browse window alone with nothing playing; in your room,
    /// the browse and player windows; Away, the cinema, with the player window too when it holds
    /// the picture (`windowInDarkSpace`).
    var wantedScenes: Set<VisionScene> {
        guard session != nil else { return [.browse] }
        switch (mode, cinemaFallback) {
        case (.window, _): return [.browse, .player]
        case (.cinema, .attachment): return [.cinema]
        case (.cinema, .windowInDarkSpace): return [.player, .cinema]
        }
    }

    /// What the director opens and dismisses to reach `wantedScenes`, marked as asked for.
    func claimSceneSteps() -> (open: [VisionScene], dismiss: [VisionScene]) {
        let wanted = wantedScenes
        let open = VisionScene.allCases.filter { wanted.contains($0) && !requestedScenes.contains($0) }
        let dismiss = VisionScene.allCases.filter { !wanted.contains($0) && requestedScenes.contains($0) }
        requestedScenes = wanted
        return (open, dismiss)
    }

    /// A scene is up. The browse window starts again from what is really shown, so a player
    /// window asked for while the app had no scene (and never opened) is asked for again.
    /// Returns whether the director should apply the steps.
    @discardableResult
    func sceneAppeared(_ scene: VisionScene) -> Bool {
        shownScenes.insert(scene)
        requestedScenes.insert(scene)
        guard scene == .browse else { return false }
        requestedScenes = shownScenes
        return true
    }

    /// The scenes whose going has been handled, by SwiftUI's `onDisappear` or by the backstop of
    /// their disconnect (`VisionSceneGone`): whichever comes first acts, the other does nothing.
    private var goneScenes: Set<ObjectIdentifier> = []

    /// A scene's content came into its window: it can go again.
    func sceneShown(_ instance: ObjectIdentifier) { goneScenes.remove(instance) }

    /// `scene` went away, told by its `onDisappear` or by its disconnect. `instance` is its window
    /// scene; each is acted on once, so a close both report is applied once. nil (a scene whose
    /// window was never seen) always acts.
    @discardableResult
    func sceneGone(_ scene: VisionScene, instance: ObjectIdentifier?) -> Bool {
        if let instance, !goneScenes.insert(instance).inserted { return false }
        return sceneDisappeared(scene)
    }

    /// The cinema's space went to the background without SwiftUI sending its content
    /// `onDisappear`: the system took it away, the Digital Crown closed it, or the app was left.
    /// Acted on as the cinema disappearing (the title pauses and comes back to the window), once
    /// for `instance` with its `onDisappear`, and the space is asked to go too, in case it is
    /// still up. Returns whether the director should apply.
    @discardableResult
    func cinemaWentToBackground(_ instance: ObjectIdentifier) -> Bool {
        guard goneScenes.insert(instance).inserted, sceneDisappeared(.cinema) else { return false }
        requestedScenes.insert(.cinema)
        return true
    }

    /// A scene went away. Closing the player window ends playback, which `wantedScenes` carries
    /// to the other scenes; closing the browse window changes nothing. The system dismissing the
    /// cinema (the Digital Crown) pauses the title and brings it back to the window; the cinema
    /// may be the last scene up, so only then does the disappearing scene apply the steps itself.
    /// A scene the director dismissed changes nothing. Returns whether the director should apply.
    @discardableResult
    func sceneDisappeared(_ scene: VisionScene) -> Bool {
        shownScenes.remove(scene)
        requestedScenes.remove(scene)
        guard let session, wantedScenes.contains(scene) else { return false }
        switch scene {
        case .player:
            if !keepPlayingInGuide() { close() }
            return false
        case .cinema:
            session.pause()
            leaveCinema()
            return true
        case .browse:
            return false
        }
    }

    /// The space could not open: the windows the director meant to dismiss are still up.
    func cinemaFailedToOpen(keeping stillOpen: [VisionScene] = []) {
        requestedScenes.remove(.cinema)
        requestedScenes.formUnion(stillOpen)
        leaveCinema()
    }

    private func leaveCinema() {
        guard mode == .cinema else { return }
        mode = .window
        rebind()
    }

    // MARK: - Sessions

    private func prepare(_ item: MediaItem, _ fromBeginning: Bool, _ sourceID: String?, _ startOffset: TimeInterval?,
                         _ queue: PlayQueue<PlaylistEntry>?) async throws -> PreparedPlayback {
        if let prepareOverride { return try await prepareOverride(item, fromBeginning) }
        return try await PlaybackStart.prepare(item, fromBeginning: fromBeginning, sourceID: sourceID, queue: queue, app: app,
                                           startOffset: startOffset)
    }

    /// `prepared` with `list` as its queue, as `PlaybackStart.prepare` makes one for a list it is handed.
    private static func prepared(_ prepared: PreparedPlayback, playing list: PlayQueue<PlaylistEntry>) -> PreparedPlayback {
        (prepared.backend as? ProviderBackend)?.register(list.entries.map(\.item))
        return PreparedPlayback(request: prepared.request, backend: prepared.backend,
                                queue: PlayQueue(entries: list.entries.map { ProviderPlaybackMetadata.listing(item: $0.item) },
                                                 startingAt: list.index))
    }

    private func makeSession(_ prepared: PreparedPlayback) -> any VisionPlaybackSession {
        if let makeSessionOverride { return makeSessionOverride(prepared) }
        let title = VisionPlayback(request: prepared.request, backend: prepared.backend, queue: prepared.queue)
        title.onPlayAlsoLike = { [weak self] in self?.play($0) }
        return title
    }

    func start(_ newSession: any VisionPlaybackSession) {
        endCorner()
        end()
        multiview?.closeAll()
        session = newSession
        newSession.onFinished = { [weak self] in self?.close() }
        rebind()
        newSession.changes
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)
        startNowPlaying(newSession)
        beginTask = Task { await newSession.begin() }
    }

    /// Registers the remote commands (no position for a channel) at the Skip Length setting, and
    /// writes the card now and whenever the session says it changed.
    private func startNowPlaying(_ newSession: any VisionPlaybackSession) {
        let defaults = UserDefaults.standard
        nowPlaying.start(live: newSession.nowPlaying?.item.isLive == true,
                         skipBack: Double(defaults.object(forKey: SkipLengthKeys.back) as? Int ?? 10),
                         skipForward: Double(defaults.object(forKey: SkipLengthKeys.forward) as? Int ?? 30)) { [weak self] in
            self?.handle($0)
        }
        publishNowPlaying()
        newSession.nowPlayingChanges
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.publishNowPlaying() }
            .store(in: &cancellables)
    }

    private func publishNowPlaying() {
        if let state = (session ?? corner)?.nowPlaying { nowPlaying.update(state) }
    }

    /// Final reports and the player stopped.
    private func end() {
        guard let session else { return }
        beginTask?.cancel()
        beginTask = nil
        if let boundSurface { session.unbind(surface: boundSurface) }
        boundSurface = nil
        session.end()
        cancellables.removeAll()
        nowPlaying.stop()
        self.session = nil
    }

    /// Binds the engine to the current mode's view. The engine moves its layer to the new view and
    /// detaches the old one, with no reload.
    private func rebind() {
        guard let session else { return }
        let target = surface(for: mode)
        guard target !== boundSurface else { return }
        session.bind(surface: target)
        boundSurface = target
    }
}
