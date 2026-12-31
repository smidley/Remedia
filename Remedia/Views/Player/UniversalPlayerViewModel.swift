// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  UniversalPlayerViewModel.swift
//  Remedia
//
//  ViewModel managing VOD playback state
//

import SwiftUI
import Combine
import UIKit
import Sentry
import AVFoundation
import AVKit

// MARK: - Post-Video State
//
// Track memory (audio + subtitle intent, resolution, migration) lives in
// Services/Playback/TrackIntent.swift.

/// State machine for post-video summary experience
enum PostVideoState: Equatable {
    case hidden
    case loading
    case showingEpisodeSummary
}

/// Seek indicator shown briefly when user taps left/right to skip
enum SeekIndicator: Equatable {
    case forward(Int)   // seconds skipped forward
    case backward(Int)  // seconds skipped backward

    var systemImage: String {
        let base: String
        switch self {
        case .forward: base = "goforward"
        case .backward: base = "gobackward"
        }
        // SF Symbols only ships numbered variants for these magnitudes; fall
        // back to the plain glyph for anything else so we never render a
        // missing-symbol box.
        let numbered: Set<Int> = [5, 10, 15, 30, 45, 60, 75, 90]
        let magnitude = abs(seconds)
        return numbered.contains(magnitude) ? "\(base).\(magnitude)" : base
    }

    var seconds: Int {
        switch self {
        case .forward(let s), .backward(let s): return s
        }
    }
}

@MainActor
final class UniversalPlayerViewModel: ObservableObject {

    // MARK: - Published State

    @Published private(set) var playbackState: UniversalPlaybackState = .idle {
        didSet {
            // Mirror playback lifecycle onto the Sentry App Hang scope so a
            // main-thread hang during e.g. loading/buffering is attributable.
            // See AppHangContext.
            guard playbackState != oldValue else { return }
            AppHangContext.setPlaybackState(playbackState.appHangLabel)
        }
    }
    // Remedia: the playhead ticks ten times a second, and as a published property each tick worked out the
    // player's SwiftUI view again. It is a plain property with a publisher of its own, which the controls,
    // Now Playing and the progress reports follow.
    private let currentTimeSubject = CurrentValueSubject<TimeInterval, Never>(0)
    private(set) lazy var currentTimePublisher = currentTimeSubject.eraseToAnyPublisher()
    private(set) var currentTime: TimeInterval {
        get { currentTimeSubject.value }
        set { currentTimeSubject.send(newValue) }
    }
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var isBuffering = false
    @Published private(set) var errorMessage: String?

    @Published var showControls = true {
        didSet {
            // Focus mode cannot outlive visible controls.
            if !showControls { controlsFocusActive = false }
        }
    }

    /// True while the focus engine is navigating the transport bar's
    /// buttons (Subtitles/Audio/Info/Skip). While active, the SwiftUI
    /// content layer is not focusable, directional input is left to the
    /// focus engine, and controls do not auto-hide.
    @Published var controlsFocusActive = false
    /// The scrub bar itself holds focus (a subset of `controlsFocusActive`).
    var scrubberOwnsFocus = false
    @Published var isScrubbing = false

    /// True while iPod-style circular clickpad rotation is actively
    /// driving the scrub (see `handleWheelScrub(by:)`). Distinct from
    /// `isScrubbing`, which also covers swipe/click-step scrubbing — this
    /// flag is only for the wheel-specific ring indicator in
    /// `PlayerProgressBarView`. Cleared 0.8s after the last rotation tick,
    /// or immediately on `commitScrub()` / `cancelScrub()`.
    @Published private(set) var wheelScrubbing = false

    /// The tiers of the pause screen (`PauseScreenView`), by time paused:
    /// `.frame` is the bare paused frame, `.info` the details over it (10 s),
    /// `.art` the title's backdrop under them (30 s), `.dimmed` the quieter,
    /// dimmer state (2 min, an OLED burn-in guard).
    enum PausePresentation: Equatable {
        case frame
        case info
        case art
        case dimmed
    }
    @Published private(set) var pausePresentation: PausePresentation = .frame

    // Remedia: who is on screen, scene by scene, where the server can say.
    @Published private(set) var sceneCast: SceneCast?

    func loadSceneCast() async {
        sceneCast = nil
        guard case .provider(let playback) = source else { return }
        let generation = itemGeneration
        let cast = await playback.provider.sceneCast(sourceID: playback.stream.source.id)
        guard generation == itemGeneration else { return }
        sceneCast = cast
    }

    /// An opened person of the scene holds the pause screen where it is, so it does not change under the reader.
    private(set) var holdsPauseScreen = false

    func holdPauseScreen(_ hold: Bool) {
        guard hold != holdsPauseScreen else { return }
        holdsPauseScreen = hold
        if hold {
            pausedPosterTimers.forEach { $0.invalidate() }
            pausedPosterTimers = []
        } else if playbackState == .paused {
            startPausedPosterTimer()
        }
    }

    /// The server a scene's people are looked up on.
    var sceneCastProviderID: String? {
        if case .provider(let playback) = source { return playback.provider.id }
        return nil
    }

    /// True in any pause-screen tier.
    var showPausedPoster: Bool { pausePresentation != .frame }

    /// Back from the pause screen returns to the paused frame, which does not exist
    /// while the engine is torn down after a sleep: Back must leave instead.
    var backReturnsToPausedFrame: Bool {
        showPausedPoster && !(aetherPlayer?.isParkedForReload ?? false)
    }

    /// Full-resolution backdrop for the pause screen (the TV renders it at native size, full-bleed).
    var ambientBackdropURL: URL? {
        artworkURL { $0.item.artwork.backdrop ?? $0.item.grandparentArtwork?.backdrop }
    }

    /// Every image the player loads picks its URL here: the provider's art, already absolute.
    private func artworkURL(_ provider: (ProviderPlayback) -> URL?) -> URL? {
        switch source {
        case .provider(let playback): return provider(playback)
        }
    }

    /// Now Playing artwork: an episode shows its season or show poster.
    var nowPlayingArtworkURL: URL? {
        artworkURL { $0.item.grandparentArtwork?.poster ?? $0.item.artwork.poster ?? $0.item.artwork.thumbnail }
    }

    /// Title logo (clearArt) for the pause screen, resolved once per item:
    /// prefer the server's clearLogo image, falling back to TMDB's
    /// images API via the shared cache (same precedence the home hero and
    /// media detail chrome use).
    @Published private(set) var titleLogoImage: UIImage?
    private var titleLogoResolveTask: Task<Void, Never>?

    @Published var shouldDismiss = false  // Used to request player dismissal on tvOS
    @Published var compatibilityNotice: String?

    // MARK: - Seek Indicator State
    /// Shows a brief indicator when user taps left/right to skip 10 seconds
    @Published var seekIndicator: SeekIndicator?
    /// A skip with the controls hidden shows AVKit's bar alone, for as long as its skip glyph.
    @Published private(set) var showsSkipBar = false

    // MARK: - Chapter Thumbnails
    private var chapterThumbnails: [Int: Data] = [:]  // index → image data

    /// Jellyfin trickplay for a provider item, tried before engine frames.
    private let providerScrubPreviews = RemediaScrubPictures()   // Remedia: one request at a time, and a conversion has them too

    /// The engine decode loop. One decode runs at a time (each one seeks the
    /// file, a range request when it is remote); a scrub that moves meanwhile
    /// parks its time in `pendingEngineThumbnailTime`, the next decode.
    private var engineThumbnailTask: Task<Void, Never>?
    private var pendingEngineThumbnailTime: TimeInterval?

    // MARK: - Skip Marker State
    @Published private(set) var activeMarker: TitleMarker? {
        didSet { if (activeMarker == nil) != (oldValue == nil) { skipPillDismissed = false } }
    }
    @Published private(set) var showSkipButton = false
    /// Menu hid the pill for this marker or this Up Next fold; it still shows in the controls.
    @Published private(set) var skipPillDismissed = false
    private var hasSkippedIntro = false
    private var skippedCreditsIds: Set<Int> = []  // Track skipped credits by ID (can have multiple)
    private var skippedCommercialIds: Set<Int> = []  // Track skipped commercials by ID
    private var skippedRecapIds: Set<Int> = []  // Track skipped recaps by ID
    private var remediaMarkersSaid: String?  // Remedia: the markers line the log has last

    private var hasTriggeredPostVideo = false
    /// Up Next was closed with a next episode waiting: the skip pill stands in for it, labelled "Up Next".
    @Published private(set) var upNextCollapsed = false {
        didSet { if upNextCollapsed != oldValue { skipPillDismissed = false } }
    }
    /// Remedia: the viewer folded Up Next away (Dismiss or Menu), as opposed to the glance folding it by itself
    /// (`RemediaUpNextWait`). A card the viewer dismissed does not come back at the title's end.
    private(set) var remediaUpNextDismissedByViewer = false

    // MARK: - Auto-Skip Countdown State
    /// Current countdown value (5...4...3...2...1), 0 means no countdown active.
    /// Runs only when the matching Auto-Skip setting (Intro/Credits/Ads) is on;
    /// drives the pill's "· N" suffix and auto-skips the active marker at 0.
    @Published var skipCountdownSeconds: Int = 0
    private var skipCountdownTimer: Timer?
    private let skipCountdownDelaySeconds: Int = 5
    /// Tracks if the user cancelled the auto-skip countdown for the CURRENT
    /// marker (Menu press): keeps the manual pill up without restarting the
    /// countdown. Reset when the active marker clears or the user seeks back.
    private var userDeclinedAutoSkip = false
    @Published var scrubTime: TimeInterval = 0 {
        // Remedia: the controls' time runs from a scrub's last movement, whatever moved it (a swipe, a held arrow's
        // fast-forward, a tap, a hop to the next chapter), so a scrub left alone is put away that long after it last moved.
        didSet { if isScrubbing, scrubTime != oldValue { startControlsHideTimer() } }
    }

    // MARK: - Post-Video State
    @Published var postVideoState: PostVideoState = .hidden
    @Published private(set) var nextEpisode: TitleMetadata?
    // Remedia: the title Up Next offers where nothing follows this one ("You May Also Like"), while the card is
    // this title's. nil for a next episode, a collection's next film and a list's next entry.
    private(set) var remediaAlsoLike: RemediaAlsoLike.Pick?
    // Remedia: this title was asked for its pick (once a title), the server is being asked now, the title was
    // finished meanwhile (its end, or Skip Credits), and the titles offered or ended in this player, which are
    // not offered again. `remediaAlsoLikePatience` is how long a lookup may take, for a test to shorten.
    private var remediaAlsoLikeAsked = false
    private var remediaAlsoLikeLooking = false
    private var remediaAlsoLikeFinished = false
    /// Remedia: the pick, while it is the title Up Next holds: what the card, the pill and the countdown go by.
    var remediaAlsoLikeUp: RemediaAlsoLike.Pick? {
        remediaAlsoLike.flatMap { $0.plays.ref.itemID == nextEpisode?.ratingKey ? $0 : nil }
    }
    private var remediaAlsoLikeSeen: Set<MediaItemRef> = []
    // Remedia: the card has been shown and has counted down or been put away: for the rest of this item it is gone for good
    // (no pill, no return at the title's end, no second lookup). Reset when a new item starts.
    private(set) var remediaAlsoLikeSpent = false
    var remediaAlsoLikePatience = RemediaAlsoLike.patience
    /// Set once the next episode has been RESOLVED EARLY for the current episode
    /// (driven by Aether's first non-nil currentAVPlayer). Guards the fetch so
    /// it runs once per episode even though currentAVPlayer re-emits on every
    /// Aether internal AVPlayer swap. Reset on episode change in playNextEpisode().
    private var nextEpisodeResolvedEarly = false
    /// Guards the Up Next panel list load so it runs once per item off the
    /// first `.playing` transition. Reset on item change alongside
    /// `nextEpisodeResolvedEarly`.
    private var upNextEpisodesLoaded = false
    /// Current season's episodes (sorted by index) for the Up Next panel. When
    /// the current episode is a season finale, the next season's opener is
    /// appended so the panel can still show an up-next row. Populated by
    /// `loadUpNextEpisodes()`, hooked off `resolveNextEpisodeEarlyIfNeeded()`;
    /// cleared on episode swap in `playNextEpisode()`.
    @Published private(set) var upNextEpisodes: [TitleMetadata] = []
    /// Cast for the Insights rail panel: TMDB credits (headshots +
    /// character names for anything with a tmdb guid), else none. Loaded once
    /// per item by the container's $itemGeneration sink; reset on item swap.
    @Published private(set) var insightsCast: [MediaPerson] = []
    /// Trivia for the Insights rail panel's Trivia section (P2a, read-only).
    /// `nil` = no trivia available (title uncovered / network failure) —
    /// the panel renders no Trivia section at all, same graceful-absent
    /// rule as `insightsCast`. Loaded in the same per-item flow as cast by
    /// `loadInsightsTrivia()`; reset on item swap.
    @Published private(set) var insightsTrivia: TitleTrivia?
    #if DEBUG
    /// Stands in for the Worker's trivia, which the simulator can't fetch.
    func debugSetInsightsTrivia(_ trivia: TitleTrivia?) { insightsTrivia = trivia }
    #endif
    /// Fact ids the Worker has auto-hidden after enough user reports.
    /// Fetched alongside trivia; empty on any failure (fail-open — showing
    /// a fact is acceptable, failing closed is not required for this list).
    @Published private(set) var suppressedTriviaIDs: Set<String> = []
    /// Item keys we've already asked the pipeline to generate this session — fire once.
    private var requestedInsightKeys: Set<String> = []
    /// Cancels the mid-playback trivia re-check on item swaps or player teardown.
    private var insightsRecheckTask: Task<Void, Never>?
    @Published var countdownSeconds: Int = 0

    /// What `countdownSeconds` started at. The one resolved copy of the
    /// autoplay setting — read it, don't re-derive it from UserDefaults.
    @Published private(set) var countdownTotalSeconds: Int = 0
    @Published var isCountdownPaused: Bool = false
    private var countdownTimer: Timer?
    /// Episodes played since the remote last started one, counting that one.
    private var episodesInARow = 1
    @Published var scrubThumbnail: UIImage?
    @Published private(set) var scrubSpeed: Int = 0  // -8...8 shuttle level (0 = not shuttling); see ShuttleGrammar
    private var scrubStartTime: Date?  // When scrubbing started (for YouTube-style acceleration)
    @Published private(set) var audioTracks: [MediaTrack] = []
    @Published private(set) var subtitleTracks: [MediaTrack] = []
    @Published private(set) var currentAudioTrackId: Int?
    @Published private(set) var currentSubtitleTrackId: Int?
    /// Active skip-back subtitle window, if the user is currently
    /// inside one. Cleared (without reverting) by any user-initiated
    /// absolute seek, manual subtitle-track change, or stopPlayback.
    private var replayWindow: ReplayWindowLogic?
    /// Subtitles turned on by tvOS's Show When Muted (aether route only).
    private var captionsOnMute = CaptionsOnMuteLogic()
    private lazy var systemCaptionsOnMute = SystemCaptionsOnMute { [weak self] in self?.updateCaptionsOnMute() }
    private var muteCaptionLog = RemediaMuteCaptionLog()  // Remedia: what the log last said of a mute
    private let playbackLog = RemediaPlaybackLog()  // Remedia: writes what the engine found and did, a title at a time
    private var compatibilityNoticeTimer: Timer?

    // MARK: - Player Instance

    /// AVPlayer for the `hls` route (the server's conversion).
    @Published private(set) var player: AVPlayer?

    /// KVO observers
    private var rateObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeObserver: Any?
    // Non-isolated reference for cleanup in deinit
    private nonisolated(unsafe) var _playerForCleanup: AVPlayer?
    private nonisolated(unsafe) var _timeObserverForCleanup: Any?

    /// The VOD player: AetherEngine, surfaced through a PlayerProtocol
    /// adapter. @Published to drive internal subscriptions that rebind the
    /// underlying AVPlayer on every Aether internal reload (audio-track
    /// switch, background reopen).
    @Published private(set) var aetherPlayer: AetherPlayer?

    /// The playing item's presentation size, mirrored from `aetherPlayer` so
    /// SwiftUI actually observes it (see the subscription in the bind block).
    /// `.zero` before the first frame and on the AVPlayer/hls route.
    @Published private(set) var videoSize: CGSize = .zero

    /// Cue store for the subtitle overlay. Fed from AetherPlayer's cue/clock
    /// publishers in bindAetherPublishers(); rendered by `CaptionOverlayView`,
    /// which PlayerContainerViewController mounts above the video surface.
    let aetherSubtitleModel = SubtitleModel()
    /// The active ASS/SSA track's script, for the caption overlay's libass layer.
    @Published private(set) var assTrack: ASSTrackSource?

    /// Local content filter (VidAngel/ClearPlay-style). Mutes language found in
    /// the title's subtitle file or on screen, and skips scenes from imported
    /// MCF/EDL lists. VOD only. Fed time + active cue text from the observers
    /// below; its `isFilterMuting` output is mirrored onto the active player.
    let contentFilter = ContentFilterManager()
    /// The speech model's run over the player's audio, and the player it reads.
    private var speechTask: Task<Void, Never>?
    private weak var speechPlayer: AetherPlayer?
    /// Words the speech model heard this item, for generated subtitles.
    private var heardWords = SpokenWordStore()
    /// The engine's cues, kept while generated subtitles hold the overlay.
    private var engineCues: [AetherSubtitleCue] = []
    private var muteEdgeWork: DispatchWorkItem?
    /// Subtitles the speech model writes from the dialogue (aether route only). Never in `subtitleTracks`.
    static let generatedSubtitleId = -2
    var showsGeneratedSubtitles: Bool { currentSubtitleTrackId == Self.generatedSubtitleId }
    /// The item generated subtitles were picked on; later items keep them unless they have real ones.
    private var generatedSubtitlesPickedOn: String?
    /// The subtitle menu: the title's tracks, plus generated ones on the aether route.
    var subtitleMenuTracks: [MediaTrack] {
        let generated = MediaTrack(id: Self.generatedSubtitleId, name: "English", language: "English",
                                   title: Self.generatedSubtitleStatus)
        return subtitleTracks + (offersGeneratedSubtitles ? [generated] : [])
    }
    var offersGeneratedSubtitles: Bool { aetherPlayer != nil }
    /// What the menu's On turns on: the showing track, else the saved language's full track.
    var subtitleOnTrackId: Int? {
        if let currentSubtitleTrackId { return currentSubtitleTrackId }
        let language = showSubtitleIntent.language ?? TrackLanguage.device
        let full = SubtitleIntent.track(language: language, forced: false, hearingImpaired: false, codec: nil)
        return TrackIntentResolver.resolveSubtitle(intent: full, in: subtitleTracks)?.id
            ?? subtitleTracks.first { !$0.isForced }?.id
            ?? subtitleMenuTracks.first?.id
    }
    /// The generated row's second line: the model's download until it is on disk.
    static var generatedSubtitleStatus: String {
        switch SpeechModelStore.shared.state {
        case .ready: return String(localized: "Generated")
        case .absent: return String(localized: "Generated, downloads 230 MB")
        case .downloading(let fraction): return String(localized: "Downloading \(Int(fraction * 100))%")
        case .failed: return String(localized: "Download failed, select to retry")
        }
    }
    /// Why the filter can't mute language on this title right now; nil when it can.
    @Published private(set) var contentFilterNotice: String?
    /// The subtitle track the filter is reading without showing it; the user's subtitles are off.
    @Published private(set) var silentSubtitleTrackId: Int?
    /// Reads image subtitle cues (PGS, VobSub) for the content filter.
    private let subtitleImageReader = SubtitleImageReader()
    /// False until the engine's load returns: its default-subtitle pick runs last and must not be pre-empted.
    private var aetherLoadReturned = false

    // MARK: - Subtitle delay (OSD stepper, sticky per item)

    /// Persistence key for this item's sticky subtitle adjustments (delay and
    /// height). Shared by both, so a title carries one identity.
    var subtitleMediaKey: String { SubtitleDelay.key(forRatingKey: metadata.ratingKey) }

    /// The global subtitle height in stepper units. Published so the overlay
    /// re-renders on a step.
    @Published private(set) var subtitleHeightUnits: Int = 0

    /// Steps the global height and persists it.
    func adjustSubtitleHeight(bySteps steps: Int) {
        SubtitleAdjustments.heightUnits = subtitleHeightUnits + steps
        subtitleHeightUnits = SubtitleAdjustments.heightUnits
    }

    /// Current subtitle delay in seconds; positive = subtitles appear later.
    var subtitleDelaySeconds: Double { aetherSubtitleModel.delaySeconds }

    /// Steps the delay and persists it for this ratingKey, so the item reopens
    /// where the user left it. Applied to BOTH routes (the model drives the
    /// aether overlay, the manager the HLS overlay) so the stepper works
    /// wherever the item routed — and keeps working across a mid-playback
    /// route change.
    func adjustSubtitleDelay(bySteps steps: Int) {
        let raw = aetherSubtitleModel.delaySeconds + Double(steps) * SubtitleAdjustments.delayStep
        let value = SubtitleAdjustments.roundedDelay(raw)
        aetherSubtitleModel.delaySeconds = value
        SubtitleAdjustments.setDelay(value, forKey: subtitleMediaKey)
    }

    /// Loads this item's stored delay into both pipelines. Called on every
    /// playback setup, including next-episode swaps on this same instance.
    private func loadStoredSubtitleDelay() {
        let value = SubtitleAdjustments.delay(forKey: subtitleMediaKey)
        aetherSubtitleModel.delaySeconds = value
        subtitleHeightUnits = SubtitleAdjustments.heightUnits
    }

    // MARK: - Metadata

    private(set) var metadata: TitleMetadata
    /// True when the user picked a version; only then does Up Next hold a tier.
    private let pickedVersion: Bool
    /// This item's version rule before any quality cap: the explicit pick, or best / Up Next tier.
    private var baseVersionChoice: VersionChoice
    /// The picked file's tier, read once so Up Next can't step down episode by episode.
    private var upNextTier: Int?
    /// Bumped when `metadata` swaps to a different item (not on in-place field
    /// fills). UI caching per-item state observes this, since `metadata` is not published.
    @Published private(set) var itemGeneration = 0
    var title: String { metadata.title ?? String(localized: "Unknown") }
    var subtitle: String? {
        if metadata.type == "episode" {
            let show = metadata.grandparentTitle ?? ""
            let season = metadata.parentIndex.map { String(localized: "S\($0)") } ?? ""
            let episode = metadata.index.map { String(localized: "E\($0)") } ?? ""
            return "\(show) \(season)\(episode)"
        }
        return metadata.year.map { String($0) }
    }

    // MARK: - Private State

    private var cancellables = Set<AnyCancellable>()

    /// AetherPlayer subscriptions, kept apart so a re-bind drops the previous set
    /// (the player is reused across episodes).
    private var aetherCancellables = Set<AnyCancellable>()

    /// True from `playNextEpisode()` committing until the next item plays. An
    /// `.ended` in this window belongs to the outgoing episode (the reused
    /// player's state subject replays on re-bind); acting on it double-autoplays.
    private var isSwappingItem = false
    // Remedia: an Up Next that asks, over a title that is over, closes the player once nothing is pressed for its
    // wait. The wait leaves a hand-over that is under way alone.
    let remediaUpNextWait = RemediaUpNextWait()
    var remediaIsHandingOver: Bool { isSwappingItem }

    /// Whether the loaded item has begun playing. The end funnel acts on
    /// `.ended` only when this is true, which rejects a stale `.ended` from the
    /// outgoing item. Cleared with `itemGeneration`.
    private var currentItemHasStarted = false
    private var controlsTimer: Timer?
    /// AVKit hides its controls 8s after the last press or focus move.
    var controlsHideDelay: TimeInterval = 8  // Remedia: not private and not fixed, so a test can shorten the wait.
    private var scrubTimer: Timer?
    /// Holds the rail at a seek's target until the picture lands there. Fed by
    /// Aether's `seekEvents`; inert on the hls route, whose AVPlayer seek
    /// completion already means landed.
    private var seekHold = SeekHoldLogic()
    /// Target of a relative seek that has not returned yet, so a second quick
    /// skip builds on it instead of on a `currentTime` that has not moved.
    private var inFlightRelativeSeekTarget: TimeInterval?
    /// Bumped by every seek, so only the newest relative seek clears the
    /// in-flight target (two targets can be EQUAL when both clamp to an end).
    private var seekGeneration = 0
    private var wheelScrubbingTimer: Timer?
    private let wheelScrubbingIdleDelay: TimeInterval = 0.8
    private var appBecameActiveObserver: Any?
    private var appBackgroundObserver: Any?
    private var appResignActiveObserver: Any?
    /// Token for the block-based `.AVPlayerItemDidPlayToEndTime` observer.
    /// Block observers are keyed by the returned token, not by `self`, so this
    /// has to be stored to be removable.
    private var itemDidPlayToEndObserver: Any?
    private var pausedDueToAppInactive: Bool = false
    private let scrubUpdateInterval: TimeInterval = 0.1  // 100ms updates for smooth scrubbing
    private var seekIndicatorTimer: Timer?
    private var pausedPosterTimers: [Timer] = []
    private static let pauseScreenSchedule: [(delay: TimeInterval, tier: PausePresentation)] =
        [(10, .info), (30, .art), (120, .dimmed)]
    /// True while a rail panel is presented, so the pause screen stays off.
    /// Set by `PlayerContainerViewController`.
    var isRailPanelOpen = false {
        didSet {
            guard isRailPanelOpen != oldValue else { return }
            if isRailPanelOpen {
                cancelPausedPosterTimer()
            } else {
                // A panel suspends the controls-hide timer (see
                // `startControlsHideTimer`); closing it has to re-arm, or the
                // rail sits there forever after one Info visit.
                startControlsHideTimer()
                if playbackState == .paused { startPausedPosterTimer() }
            }
        }
    }
    private var aetherStallWatchdogTask: Task<Void, Never>?
    private let aetherStallRecoveryDelay: TimeInterval = 20
    private let aetherStallFailureDelay: TimeInterval = 20

    // MARK: - Playback Context

    private(set) var startOffset: TimeInterval?
    /// Where the item comes from: set at the start, and again at each swap or reload.
    private(set) var source: PlaybackSource

    // MARK: - Progress Reporting

    private let reportingInterval: TimeInterval = 10
    private var lastReportedTime: TimeInterval = 0
    // Remedia: the title this player marked watched at its credits, and the position it did so at:
    // marked watched while it plays on, a later stop is its resume point again (`reportFinalProgress`).
    private var remediaWatchedAt: (item: MediaItemRef, time: TimeInterval)?
    /// `.provider` only: the play session's reporter. Recreated when the
    /// stream (and with it the play session) changes; nil once stopped.
    private var providerReporter: (any ProgressReporter)?
    private var providerReporterStarted = false
    /// Provider reports run in call order: a progress must never reach the
    /// server ahead of the start it follows.
    private var providerReportTail: Task<Void, Never>?

    // MARK: - Loading Screen Images (passed from detail view for instant display)

    // Remedia: published, where it was a `let`. A backdrop still on its way when the player opens joins the loading screen.
    @Published private(set) var loadingArtImage: UIImage?
    let loadingThumbImage: UIImage?
    // Remedia: the picture of the page Play was pressed on, which the player holds over its loading screen until
    // the title plays (`RemediaPlayCarry`). Nil for a title started anywhere else, and once the picture is let go.
    @Published var remediaCarried: UIImage?
    /// Season/show poster fetched for Now Playing artwork (episodes only)
    private var seasonPosterImage: UIImage?

    // MARK: - Stream URL (computed once)

    @Published private(set) var streamURL: URL?
    private(set) var streamHeaders: [String: String] = [:]
    /// Single-flight guard so concurrent starts/retries don't race URL preparation.
    private var streamPreparationTask: Task<Void, Never>?
    /// Playback startup/fallback plan for the direct-play-first policy.
    private(set) var playbackPlan: PlaybackPlan?
    /// The route serving playback right now. Starts as the plan's primary and
    /// flips on HLS fallback; `playbackPlan.primary` is what was planned.
    private var activeRoute: PlaybackRoute?
    /// One-shot direct-play -> HLS fallback guards (prevents loops).
    private var hasAttemptedRemediaHLSFallback = false
    private var isAttemptingRemediaHLSFallback = false
    /// Remedia: what the engine has said of the title being loaded (`RemediaPlaybackRescue`).
    private var rescue = RemediaPlaybackRescue()
    /// Remedia: the show, or the film, whose sound the engine makes again because the Apple TV
    /// refused it as it was written. Its later episodes load that way from the start.
    private var remadeSoundFor: String?
    private var soundKey: String { metadata.grandparentRatingKey ?? metadata.ratingKey ?? "" }
    private var remakesSound: Bool { remadeSoundFor == soundKey }
    /// Remedia: the show an episode's subtitle choice is kept under; nil (the global intent) for anything else.
    private var subtitleShow: String? {
        guard case .provider(let playback) = source else { return nil }
        return TrackIntentStore.subtitleShow(of: playback.detail.item)
    }
    /// Remedia: the subtitle intent this title resolves against: its show's, else the global one.
    private var showSubtitleIntent: SubtitleIntent { TrackIntentStore.effectiveSubtitleIntent(forShow: subtitleShow) }
    /// Remedia: the audio intent this title resolves against: its show's, else the global one.
    private var showAudioIntent: AudioIntent { TrackIntentStore.effectiveAudioIntent(forShow: subtitleShow) }

    // MARK: - Streaming Quality State

    /// The quality picked in the player; nil follows the Home or Away setting. Lives for this player session.
    private var sessionQuality: StreamingQuality?

    /// AVKit's tvOS speed set. A model lives for one item, so it starts at 1x.
    static let playbackSpeeds: [Float] = [0.5, 1, 1.25, 1.5, 2]
    private(set) var playbackSpeed: Float = 1

    func setPlaybackSpeed(_ speed: Float) {
        playbackSpeed = speed
        aetherPlayer?.playbackRate = speed
        guard let player else { return }
        player.defaultRate = speed
        if player.timeControlStatus != .paused { player.rate = speed }
    }
    /// The quality in effect: the session pick, else the Home or Away setting.
    @Published private(set) var qualityChoice: StreamingQuality = .original
    /// What is playing: the untouched file, or a transcode at a step.
    @Published private(set) var activeStreamPlan: StreamPlan = .original
    private var isHomeLocation = true
    /// Last successful probe; Up Next and menu changes reuse it for 10 minutes.
    private var lastThroughput: (kbps: Int, at: Date)?
    private var stallTracker = StallTracker()
    private var longStallTask: Task<Void, Never>?
    /// Quality and track reloads run one at a time, in order.
    private var streamWorkTask: Task<Void, Never>?
    private var isReloadingStream = false
    private var trackReloadQueued = false
    /// The picks the server's transcode was started with; seeds the HLS track ids.
    private var transcodeTrackIDs: TrackPicks?
    /// `.provider`: the version the next quality reload plays, when the cap moved off the playing one.
    private var providerTargetSourceID: String?

    /// Causal-chain diagnostics for this playback session. Carries the ORIGINAL
    /// (primary-route) failure through to whatever error finally surfaces, so a
    /// fallback failure never reports itself as the root cause.
    private let diagnostics = PlaybackDiagnostics()

    // MARK: - Play Queue

    /// The playlist being played, by position; nil plays one title with series Up Next.
    private(set) var playQueue: PlayQueue<PlaylistEntry>?
    // MARK: - Next Episode Data

    /// `.provider` only: the item behind each Up Next shim, by its ratingKey,
    /// so a chosen row plays its own `MediaItem`.
    private var providerEpisodeItems: [String: MediaItem] = [:]
    /// `.provider` only: this item's Up Next fetch, shared by every caller
    /// for one `itemGeneration`. A fetch that found nothing is dropped so the
    /// next caller asks again.
    private var providerUpNextFetch: (generation: Int, task: Task<(season: [MediaItem], next: MediaItem?), Never>)?
    /// `.provider` only: the next episode's prepare, keyed by its ratingKey,
    /// shared by the countdown-start prepare and the swap.
    private var nextProviderPrepare: (key: String, task: Task<ProviderPlayback?, Never>)?
    /// Shown on the post-video page when the next episode can't be prepared.
    @Published private(set) var nextEpisodeError: String?
    /// Bumped by every `stopPlayback()`, so a swap that awaited its provider
    /// can tell the player was torn down meanwhile.
    private var stopCount = 0

    // MARK: - Initialization

    /// Pre-play subtitle choice from the item-detail picker. Distinguishes
    /// "user hasn't picked yet" from "user explicitly turned subs off"
    /// from "user picked this specific subtitle track".
    enum InitialSubtitleSelection {
        case auto              // No preselection — fall through to the stored SubtitleIntent.
        case off               // User explicitly chose Off in the pre-play picker.
        case track(id: Int)    // User picked a specific subtitle track.
    }

    private init(
        metadata: TitleMetadata,
        source: PlaybackSource,
        startOffset: TimeInterval? = nil,
        playQueue: PlayQueue<PlaylistEntry>? = nil,
        loadingArtImage: UIImage? = nil,
        loadingThumbImage: UIImage? = nil,
        initialAudioTrackId: Int? = nil,
        initialSubtitleSelection: InitialSubtitleSelection = .auto,
        preferredMediaID: String? = nil
    ) {
        // The chosen version goes first, so every `Media.first` read plays it.
        var metadata = metadata
        let selection = VersionRanking.select(preferredMediaID.map(VersionChoice.source) ?? .best,
                                              in: metadata.Media ?? [])
        if !selection.media.isEmpty { metadata.Media = selection.media }
        self.pickedVersion = preferredMediaID != nil
        self.baseVersionChoice = preferredMediaID.map(VersionChoice.source) ?? .best
        self.metadata = metadata
        self.source = source
        self.startOffset = startOffset
        self.playQueue = playQueue
        self.loadingArtImage = loadingArtImage
        self.loadingThumbImage = loadingThumbImage
        self.initialAudioTrackId = initialAudioTrackId
        self.initialSubtitleSelection = initialSubtitleSelection
        // The server's duration until the engine reports its own, so the bar's
        // fill shows with the first times instead of a second after them.
        self.duration = Self.metadataDuration(metadata)

        let isAirPlayRoute = Self.isAirPlayOutput()
        let hasDolbyVision = metadata.hasDolbyVision

        // Get container format for logging
        let container = metadata.Media?.first?.Part?.first?.container?.lowercased() ?? ""

        let dvProfile = metadata.Media?.first?.Part?.first?.Stream?
            .first { $0.isVideo && (($0.DOVIProfile != nil) || ($0.DOVIPresent == true)) }?
            .DOVIProfile

        DiagLog.notice(.playback, "Selected: DV=\(hasDolbyVision) profile=\(dvProfile ?? -1) container=\(container) airPlay=\(isAirPlayRoute)")

        setupPlayer()

        addPlaybackSelectionBreadcrumb(reason: "init")
        remediaUpNextWait.follow(self)   // Remedia: an Up Next that asks does not wait for good
    }

    /// Play any `MediaProvider` item. The chrome reads a display-only
    /// `TitleMetadata` shim; stream, tracks and reporting come from the provider.
    convenience init(
        providerPlayback: ProviderPlayback,
        startOffset: TimeInterval?,
        playQueue: PlayQueue<PlaylistEntry>? = nil,
        loadingArtImage: UIImage? = nil,
        loadingThumbImage: UIImage? = nil,
        preferredMediaID: String? = nil
    ) {
        self.init(
            metadata: ProviderPlaybackMetadata.make(
                detail: providerPlayback.detail,
                source: providerPlayback.stream.source,
                extras: providerPlayback.extras
            ),
            source: .provider(providerPlayback),
            startOffset: startOffset,
            playQueue: playQueue,
            loadingArtImage: loadingArtImage,
            loadingThumbImage: loadingThumbImage,
            preferredMediaID: preferredMediaID
        )
        setProviderStream(providerPlayback)
        // Lets `preparedNextProviderPlayback` start any entry.
        for entry in playQueue?.entries ?? [] {
            providerEpisodeItems[entry.item.ref.itemID] = entry.item
        }
    }

    /// Store the provider's current stream and a reporter for its play
    /// session. A new stream is a new play session, so the reporter follows it.
    private func setProviderStream(_ playback: ProviderPlayback) {
        source = .provider(playback)
        providerReporter = playback.provider.progressReporter(
            for: playback.item.ref,
            sourceID: playback.stream.source.id,
            playSessionID: playback.stream.playSessionID
        )
        providerReporterStarted = false
        if playback.extrasPending { loadProviderMarkers(playback) }
    }

    /// Skip markers for a provider item that `prepare` left for later: fetched alongside the start
    /// and applied when they arrive.
    private func loadProviderMarkers(_ playback: ProviderPlayback) {
        let ref = playback.item.ref
        Task { [weak self] in
            let extras = await playback.provider.playbackExtras(for: ref, sourceID: playback.stream.source.id)
            // The source still being this item is the staleness check: an autoplay swap moves it.
            guard let self, case .provider(var current) = self.source, current.item.ref == ref else { return }
            current.extras = extras
            current.extrasPending = false
            self.source = .provider(current)
            let markers = ProviderPlaybackMetadata.markers(from: extras)
            if !markers.isEmpty { self.metadata.Marker = markers }
        }
    }

    /// The provider stream's first route. A direct-play stream goes to Aether
    /// and can fall back to a provider transcode; a transcode plays on AVPlayer
    /// with nothing behind it. nil when the provider gave no URL.
    static func initialRoutes(for stream: StreamInfo) -> (primary: PlaybackRoute, hasTranscodeFallback: Bool)? {
        guard let url = stream.source.streamURL else { return nil }
        // Jellyfin carries auth in the URL, so most streams have no headers.
        let headers = stream.headers.isEmpty ? nil : stream.headers
        switch stream.source.streamKind {
        case .hlsTranscode:
            return (.hls(url: url, headers: headers), false)
        case .directPlay, .progressiveTranscode:
            return (.aether(url: url, headers: headers), true)
        }
    }

    private static func metadataDuration(_ metadata: TitleMetadata) -> TimeInterval {
        metadata.duration.map { TimeInterval($0) / 1000 } ?? 0
    }

    private func setupPlayer() {
        bindPlayerState()
        observeAppLifecycle()
        observeContentFilter()
    }

    /// Mirror the content filter's mute decision onto the active player. The
    /// filter is fed active subtitle text from `applyContentFilter(at:)` on the
    /// time tick (using the on-screen cue set for whichever route is active).
    private func observeContentFilter() {
        contentFilter.$isFilterMuting
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] muting in
                self?.applyContentFilterMute(muting)
            }
            .store(in: &cancellables)

        // An image cue's words arrive after the tick that asked for them.
        subtitleImageReader.onRead = { [weak self] in
            guard let self else { return }
            self.contentFilter.subtitleLinesDidChange(self.subtitleLinesForFilter(at: self.currentTime))
        }

        // On-device speech places muted words on the audio and writes generated subtitles (aether route only).
        $aetherPlayer
            .combineLatest(contentFilter.$isEnabled.combineLatest(contentFilter.$isPaused).map { $0 && !$1 },
                           $currentSubtitleTrackId, SpeechModelStore.shared.$state)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] player, filtering, subtitle, model in
                let captions = subtitle == Self.generatedSubtitleId
                self?.syncSpeechRecognition(player: player, wanted: (filtering || captions) && model == .ready)
            }
            .store(in: &cancellables)

        // Pausing, Settings, or a list or file arriving all change whether a track is read unseen.
        contentFilter.$isEnabled
            .combineLatest(contentFilter.$isPaused, contentFilter.$hasLanguageSource)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncSilentSubtitleRead() }
            .store(in: &cancellables)

        // A fresh player instance (e.g. the HLS fallback mid-item) starts
        // unmuted; re-assert the filter's current decision when either player
        // slot changes so a mute window survives the swap.
        $aetherPlayer.combineLatest($player)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] aether, avPlayer in
                guard let self, self.contentFilter.isFilterMuting else { return }
                aether?.setMuted(true)
                avPlayer?.isMuted = true
            }
            .store(in: &cancellables)
    }

    /// Silence (or restore) the active player's audio for the filter. Aether's
    /// `setMuted` persists across the engine's internal player swaps; the HLS
    /// route mutes the AVPlayer directly.
    private func applyContentFilterMute(_ muting: Bool) {
        aetherPlayer?.setMuted(muting)
        player?.isMuted = muting
    }

    /// Apply the content filter at the given playhead: seek past a scene-skip
    /// window when one is entered. Muting is handled reactively via the
    /// published `isFilterMuting`. Called from both time observers.
    private func applyContentFilter(at time: TimeInterval) {
        // Off for the item (settings are read once, in beginItem): every step below is a no-op
        // unless leftover state from an enabled item still needs clearing.
        if !contentFilter.isEnabled, silentSubtitleTrackId == nil, contentFilterNotice == nil,
           !contentFilter.isFilterMuting { return }
        // Feed the currently on-screen dialogue so language cues mute in sync.
        // Cues resolve on the sourceTime axis, honoring the subtitle delay. On
        // the HLS route only a shown text track feeds this; otherwise language
        // muting comes from the subtitle file the filter reads itself (see
        // `contentFilterItem()`).
        readSubtitleImages(at: time)
        contentFilter.subtitleLinesDidChange(subtitleLinesForFilter(at: time))
        // The delay stepper only moves what's on screen on the aether route.
        contentFilter.displayedSubtitleDidChange(
            streamKey: aetherPlayer == nil
                ? nil
                : subtitleTracks.first(where: { $0.id == currentSubtitleTrackId })?.subtitleKey,
            delay: aetherSubtitleModel.delaySeconds)
        syncSilentSubtitleRead()
        // Only the aether route gives the filter cues to read.
        let tracks = aetherPlayer == nil ? [] : subtitleTracks
        // With nothing to read, the words the speech model hears are filtered directly.
        let speechOnly = speechTask != nil && !contentFilter.hasLanguageSource
            && !tracks.contains(where: ContentFilterSources.isReadable)
        contentFilter.setSpeechOnly(speechOnly)
        let notice = !contentFilter.isEnabled || speechOnly ? nil : ContentFilterSources.languageNotice(
            hasLanguageSource: contentFilter.hasLanguageSource,
            shown: tracks.first(where: { $0.id == currentSubtitleTrackId }),
            tracks: tracks)
        if notice != contentFilterNotice { contentFilterNotice = notice }

        let skipTarget = contentFilter.timeDidUpdate(time, allowSkip: !isScrubbing)
        scheduleMuteEdge(after: time)
        guard let skipTarget else { return }
        // A window that runs to (or past) the end of the item would otherwise
        // seek beyond EOF; land just short so playback ends normally instead.
        let target = duration > 0 ? min(skipTarget, max(0, duration - 0.25)) : skipTarget
        Task { [weak self] in
            // Exact: a keyframe landing would replay the scene being skipped.
            await self?.seek(to: target, revealsControls: false, exact: true)
        }
    }

    /// Start, move or end the filter's unseen read of an embedded subtitle track.
    /// Never saves a preference: the user's subtitles stay Off.
    private func syncSilentSubtitleRead() {
        guard aetherLoadReturned || aetherPlayer == nil else { return }
        let wanted = !contentFilter.isEnabled || contentFilter.isPaused || !contentFilter.readsSubtitleText
            ? nil : ContentFilterSources.silentTrack(
                in: aetherPlayer == nil ? [] : subtitleTracks,
                shownTrackId: showsGeneratedSubtitles ? nil : currentSubtitleTrackId,
                hasLanguageSource: contentFilter.hasLanguageSource)?.id
        guard wanted != silentSubtitleTrackId else { return }
        silentSubtitleTrackId = wanted
        // A track the user has on already holds the engine's one selection.
        if currentSubtitleTrackId == nil || showsGeneratedSubtitles { aetherPlayer?.selectSubtitleTrack(id: wanted) }
    }

    /// Have the image cues around the playhead read (PGS, VobSub), ahead of
    /// time so a line's words are known before it is spoken.
    private func readSubtitleImages(at time: TimeInterval) {
        let trackId = showsGeneratedSubtitles ? silentSubtitleTrackId : currentSubtitleTrackId ?? silentSubtitleTrackId
        guard contentFilter.isEnabled, !contentFilter.isPaused, !contentFilter.hasLanguageSource,
              contentFilter.readsSubtitleText,
              let track = subtitleTracks.first(where: { $0.id == trackId }),
              ContentFilterSources.isReadable(track), !ContentFilterSources.isTextSubtitle(codec: track.codec)
        else { return subtitleImageReader.read([]) }
        let now = time - aetherSubtitleModel.delaySeconds
        subtitleImageReader.read(filterCues.compactMap { cue in
            guard cue.endTime >= now, cue.startTime <= now + 30, case .image(let image, _) = cue.body else { return nil }
            return image
        })
    }

    /// What the content filter needs to know about the current item. The
    /// subtitle file is one of the item's external streams, fetched with the same
    /// URL shape the engine registers them with (`aetherExternalSubtitles`).
    private func contentFilterItem() -> ContentFilterItem {
        let guids = metadata.Guid?.compactMap(\.id) ?? []
        let part = metadata.Media?.first?.Part?.first
        let transcript = contentFilterTranscript()

        return ContentFilterItem(
            ratingKey: metadata.ratingKey,
            imdbID: guids.lazy.compactMap { TitleMetadata.extractImdbId(from: $0) }.first,
            tmdbID: guids.lazy.compactMap { TitleMetadata.extractTmdbId(from: $0) }.first.map { String($0) },
            tvdbID: guids.lazy.compactMap { TitleMetadata.extractTvdbId(from: $0) }.first.map { String($0) },
            fileName: part?.file.flatMap { ContentFilterItem.baseName(ofPath: $0) },
            duration: metadata.duration.map { TimeInterval($0) / 1000 },
            transcript: transcript
        )
    }

    /// The subtitle file the content filter reads for language muting.
    var contentFilterTranscriptURL: URL? { contentFilterTranscript()?.url }

    /// A provider sidecar's key is its own URL (see `ProviderPlaybackMetadata`), used as is.
    private func contentFilterTranscript() -> ContentFilterItem.TranscriptSource? {
        let streams = metadata.Media?.first?.Part?.first?.Stream ?? []
        guard let stream = ContentFilterSources.transcriptStream(in: streams), let key = stream.key else { return nil }
        return URL(string: key).map { ContentFilterItem.TranscriptSource(url: $0, format: stream.codec ?? "", streamKey: key) }
    }

    /// The subtitle lines currently on screen, as plain text, for the content
    /// filter's language matching.
    /// Cue-axis time the video shows at `hostTime`, for the libass layer's
    /// display link. nil when there is no Aether presentation timebase.
    func subtitleSourceTime(atHostTime hostTime: CFTimeInterval) -> Double? {
        aetherPlayer?.sourceTime(atHostTime: hostTime)
    }

    /// The cues of the track the engine reads (the overlay may be showing generated ones).
    private var filterCues: [AetherSubtitleCue] { showsGeneratedSubtitles ? engineCues : aetherSubtitleModel.cues }

    /// Cues near the playhead from the track the engine reads, on the audio's
    /// axis, so the filter knows a muted line before it is spoken.
    private func subtitleLinesForFilter(at time: TimeInterval) -> [SubtitleLine] {
        let delay = aetherSubtitleModel.delaySeconds
        return filterCues.compactMap { cue in
            let start = cue.startTime + delay, end = cue.endTime + delay
            guard end > time - 1, start < time + 6, let text = filterText(for: cue) else { return nil }
            return SubtitleLine(id: cue.id, start: start, end: end, text: text)
        }
    }

    private func filterText(for cue: AetherSubtitleCue) -> String? {
        switch cue.body {
        case .text(let string): return string
        case .styledText(let runs): return runs.map(\.text).joined()
        case .image(let image, _): return subtitleImageReader.text(for: image)
        case .assEvents(let lines):
            // Words only: the Style, Name and Effect fields and the tag
            // names would otherwise reach the profanity matcher as words.
            let text = ASSEventLine.lines(in: lines)
                .filter { !$0.isDrawing }
                .map(\.plainText)
                .joined(separator: "\n")
            return text.isEmpty ? nil : text
        }
    }

    /// Run the speech model on this player's audio while filtering wants it.
    private func syncSpeechRecognition(player: AetherPlayer?, wanted: Bool) {
        guard let player, wanted else {
            speechTask?.cancel()
            speechTask = nil
            speechPlayer = nil
            return
        }
        guard speechPlayer !== player || speechTask == nil else { return }
        speechTask?.cancel()
        speechPlayer = player
        let audio = player.playbackAudio()
        let filter = contentFilter
        speechTask = Task.detached(priority: .utility) { [weak self] in
            guard let models = await SpeechModelStore.load() else { return }
            await SpeechWordRecognizer.run(models: models, audio: audio) { [weak self] words, range in
                await filter.wordsHeard(words, covering: range)
                await self?.captionWordsHeard(words, covering: range)
            }
        }
    }

    /// On an item after the one they were picked on, generated subtitles give way to real English ones.
    private func preferRealSubtitlesOverGenerated() {
        guard showsGeneratedSubtitles, metadata.ratingKey != generatedSubtitlesPickedOn,
              let real = subtitleTracks.first(where: {
                  !$0.isForced && TrackLanguage.normalize($0.languageCode ?? $0.language) == "eng"
              }) else { return }
        selectSubtitleTrackWithoutSaving(id: real.id)
    }

    static let generatedSubtitlesFallbackKey = "generatedSubtitlesFallback"

    /// Settings → Generated Subtitles: subtitles set to Always, no track in that language, English or unlabeled audio.
    private func fallBackToGeneratedSubtitles() {
        guard SettingsStore.bool(Self.generatedSubtitlesFallbackKey, default: false),
              offersGeneratedSubtitles, currentSubtitleTrackId == nil, !subtitlesPickedOff,
              case .track(_, false, _, _) = showSubtitleIntent,
              playingAudioLanguage.map({ TrackLanguage.normalize($0) == "eng" }) ?? true else { return }
        if case .off = initialSubtitleSelection { return }
        selectSubtitleTrackWithoutSaving(id: Self.generatedSubtitleId)
    }

    private func captionWordsHeard(_ words: [SpokenWord], covering range: ClosedRange<Double>) {
        heardWords.add(words, covering: range)
        if showsGeneratedSubtitles { aetherSubtitleModel.update(cues: generatedCues()) }
    }

    private func generatedCues() -> [AetherSubtitleCue] {
        SpeechCaptions.lines(from: heardWords.words).map { line in
            AetherSubtitleCue(id: Int(line.start * 1000), startTime: line.start, endTime: line.end, body: .text(line.text))
        }
    }

    /// Act on a mute edge due before the next tick at the moment it is due,
    /// read from the player's own clock, so a word is cut on time.
    private func scheduleMuteEdge(after time: TimeInterval) {
        muteEdgeWork?.cancel()
        muteEdgeWork = nil
        guard playbackState == .playing,
              let edge = contentFilter.nextMuteEdge(after: time), edge - time < 0.25 else { return }
        let now = aetherPlayer?.sourceTime(atHostTime: CACurrentMediaTime()) ?? time
        let work = DispatchWorkItem { [weak self] in self?.contentFilter.clockDidReach(edge + 0.001) }
        muteEdgeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, edge - now), execute: work)
    }

    /// Clear any prepared stream state so the next startup recomputes route + URLs.
    private func resetPreparedStreamContext() {
        streamPreparationTask?.cancel()
        streamPreparationTask = nil
        streamURL = nil
        streamHeaders = [:]
        playbackPlan = nil
        activeRoute = nil
    }

    /// Ensure stream URL preparation runs at most once for a startup attempt.
    private func ensureStreamURLPrepared(forceRefresh: Bool = false) async {
        if forceRefresh {
            resetPreparedStreamContext()
        }

        if streamURL != nil {
            return
        }

        if let task = streamPreparationTask {
            await task.value
            return
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.prepareStreamURL()
        }
        streamPreparationTask = task
        await task.value

        if streamPreparationTask != nil {
            streamPreparationTask = nil
        }
    }

    /// Observe app lifecycle to pause playback when app goes to background
    /// Only pauses on actual background entry (not Control Center overlay)
    private func observeAppLifecycle() {
        // Only pause when actually entering background (home button, sleep, etc.)
        // This does NOT fire for Control Center overlay on tvOS
        appBackgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {   // queue: .main
                guard let self else { return }
                // Before the Aether early-return: a torn-down engine reports buffering
                // forever, and the watchdog must not wake it. Hopped because the
                // closure is not statically isolated.
                Task { @MainActor [weak self] in
                    self?.cancelAetherStallWatchdog()
                }
                // HLS route only: AetherPlayer handles background itself, and pausing
                // here would make a watching user return paused.
                if self.aetherPlayer != nil { return }
                if self.playbackState == .playing {
                    self.pausedDueToAppInactive = true
                    print("[Player] App entering background — pausing")
                    Task { @MainActor in
                        self.pause()
                    }
                }
            }
        }

        // The screensaver is a resign-active, not a background, so the handler
        // above misses it; stop the watchdog resuming a paused session.
        appResignActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Hopped onto the main actor for the same reason as the buffering
            // observer above: delivery is already on `.main`, but the closure
            // is not statically isolated. The capture is repeated on the Task
            // rather than reusing the enclosing closure's, which would be a
            // reference to a captured var from concurrently-executing code.
            Task { @MainActor [weak self] in
                self?.cancelAetherStallWatchdog()
            }
        }

        // When returning from background, keep paused (user must manually resume)
        appBecameActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {   // queue: .main
                guard let self else { return }
                if self.pausedDueToAppInactive {
                    self.pausedDueToAppInactive = false
                }
                // The foreground reload rebuffers by design.
                Task { @MainActor [weak self] in
                    self?.stallTracker.noteSeekOrLoad(at: Date())
                }
            }
        }
    }

    func prepareStreamURL() async {
        guard metadata.ratingKey != nil else { return }
        // Sticky per-item subtitle delay (OSD stepper).
        loadStoredSubtitleDelay()
        if case .provider(let playback) = source { prepareProviderStream(playback) }
    }

    /// `.provider` half of `prepareStreamURL`. The provider's URL carries
    /// its own auth, so no headers. A direct-play stream gets an `.hls`
    /// fallback in the plan so `planHasHLSFallback` arms the Aether-failure
    /// fallback; its URL is a placeholder nobody reads, because the transcode
    /// is only requested from the provider when the fallback actually fires.
    private func prepareProviderStream(_ playback: ProviderPlayback) {
        let quality = playback.quality
        qualityChoice = quality.choice
        activeStreamPlan = quality.plan
        isHomeLocation = quality.isHome
        if let throughput = quality.throughput { lastThroughput = throughput }
        stallTracker = StallTracker()
        guard let plan = Self.providerPlan(for: playback.stream),
              let url = playback.stream.source.streamURL else { return }
        playbackPlan = plan
        activeRoute = plan.primary
        streamURL = url
        streamHeaders = playback.stream.headers
        AppHangContext.setPlaybackRoute(plan.primary.description)
        diagnostics.setMedia(metadata, route: plan.primary.description, startOffset: startOffset,
                             quality: quality.choice.rawValue, location: quality.isHome ? "home" : "away")
        diagnostics.step("route_selected", detail: plan.description)
    }

    private static func providerPlan(for stream: StreamInfo) -> PlaybackPlan? {
        guard let routes = initialRoutes(for: stream), let url = stream.source.streamURL else { return nil }
        return PlaybackPlan(
            policy: .directPlayFirst,
            primary: routes.primary,
            fallbacks: routes.hasTranscodeFallback ? [.hls(url: url, headers: nil)] : [],
            reasoning: ["provider stream: \(stream.source.streamKind)"]
        )
    }

    /// Whether the server's conversion can pass the audio through (`StreamingModeInfo.conversionPassesAudio`).
    private static func isAudioDirectStreamCapable(_ metadata: TitleMetadata) -> Bool {
        StreamingModeInfo.conversionPassesAudio(of: metadata, toAirPlay: isAirPlayOutput())
    }

    /// Per-category delivery mode for the Info sheet. Branches on the route, not
    /// on whether `aetherPlayer` exists, which is nil around startup and teardown.
    var streamingModeInfo: StreamingModeInfo {
        if case .aether = activeRoute { return StreamingModeInfo(metadata: metadata, onEngine: true, toAirPlay: false) }
        return StreamingModeInfo(metadata: metadata, onEngine: false, toAirPlay: Self.isAirPlayOutput())
    }

    /// Check if the current audio output is AirPlay.
    private static func isAirPlayOutput() -> Bool {
        guard PlaybackAudioSessionConfigurator.isAirPlayRouteActive() else {
            return false
        }

        let session = AVAudioSession.sharedInstance()
        _ = session.currentRoute.outputs.first(where: { $0.portType == .airPlay })
        return true
    }

    private func bindPlayerState() {
        // Nothing to bind at init — observers are set up in setupAVPlayerObservers()
        // when the player is created during startPlayback()
    }

    // MARK: - AVPlayer Observation (standard KVO)

    /// Set up KVO observers on the current AVPlayer + AVPlayerItem.
    private func setupAVPlayerObservers() {
        guard let player = player else { return }

        // Rate changes → play/pause state
        rateObservation = player.observe(\.rate, options: [.new]) { @Sendable [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if player.rate > 0 {
                    self.updatePlaybackState(.playing)
                } else if self.playbackState == .playing {
                    let item = player.currentItem
                    let bufEmpty = item?.isPlaybackBufferEmpty ?? true
                    let keepUp = item?.isPlaybackLikelyToKeepUp ?? false
                    let time = String(format: "%.1f", item?.currentTime().seconds ?? 0)
                    let loaded = item?.loadedTimeRanges.first?.timeRangeValue
                    let loadedEnd = loaded.map { String(format: "%.1f", CMTimeGetSeconds($0.start) + CMTimeGetSeconds($0.duration)) } ?? "?"
                    print("[Player] rate→0 (was playing) at \(time)s bufEmpty=\(bufEmpty) keepUp=\(keepUp) tcs=\(player.timeControlStatus.rawValue) loadedTo=\(loadedEnd)s")
                    self.updatePlaybackState(.paused)
                }
            }
        }

        // Buffering detection
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { @Sendable [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let reason = player.reasonForWaitingToPlay?.rawValue ?? "none"
                switch player.timeControlStatus {
                case .waitingToPlayAtSpecifiedRate:
                    if self.playbackState != .buffering {
                        print("[Player] AVPlayer: waitingToPlay (reason=\(reason), rate=\(player.rate))")
                    }
                    self.updatePlaybackState(.buffering)
                case .playing:
                    print("[Player] AVPlayer: playing (rate=\(player.rate))")
                    if self.playbackState == .buffering {
                        self.updatePlaybackState(.playing)
                    }
                case .paused:
                    print("[Player] AVPlayer: paused (rate=\(player.rate))")
                    break  // Handled by rate observer
                @unknown default:
                    break
                }
            }
        }

        // Player item status → ready/failed
        if let item = player.currentItem {
            print("[Player] Setting up item status observer (current status: \(item.status.rawValue), item: \(item))")
            itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] item, _ in
                let statusVal = item.status.rawValue
                print("[Player] AVPlayerItem KVO fired: status=\(statusVal) error=\(item.error?.localizedDescription ?? "nil")")
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch item.status {
                    case .readyToPlay:
                        print("[Player] AVPlayerItem status: readyToPlay")
                        let dur = item.duration.seconds
                        if dur.isFinite { self.duration = dur }
                        self.updateTrackLists()
                    case .failed:
                        let message = item.error?.localizedDescription ?? "Playback failed"
                        DiagLog.error(.playback, "HLS item failed: \(item.error.map(DiagLog.describe) ?? message)")
                        // Teardown races (session ending, transcode stopped
                        // server-side) land here as NSURLError -999 on
                        // `item.error`. That is not a playback failure — don't
                        // report it and don't burn the one-shot HLS fallback on
                        // an item nobody is watching any more.
                        if let itemError = item.error, isCancellationError(itemError) {
                            print("[Player] AVPlayerItem failed with cancellation — ignoring")
                            break
                        }
                        // Recorded even when the HLS fallback rescues it.
                        let itemError = item.error ?? PlayerError.loadFailed(message)
                        self.diagnostics.recordPrimaryFailure(
                            itemError,
                            kind: self.classifyDirectPlayFailure(PlayerError.loadFailed(message)),
                            route: self.activeRoute?.description.lowercased() ?? "unknown"
                        )
                        if self.shouldAttemptRemediaFallbackOnItemFailure() {
                            let failureKind = self.classifyDirectPlayFailure(PlayerError.loadFailed(message))
                            let resumeTime = self.currentTime
                            self.updatePlaybackState(.loading)
                            Task { @MainActor [weak self] in
                                guard let self else { return }
                                do {
                                    try await self.attemptRemediaHLSFallback(
                                        resumeTime: resumeTime,
                                        reason: "avplayer_item_failed",
                                        failureKind: failureKind
                                    )
                                    self.player?.play()
                                } catch {
                                    let technicalMessage = error.localizedDescription
                                    if let playerError = error as? PlayerError {
                                        self.errorMessage = playerError.userFacingDescription
                                    } else {
                                        self.errorMessage = PlayerError.loadFailed(message).userFacingDescription
                                    }
                                    self.updatePlaybackState(.failed(.loadFailed(technicalMessage)))
                                }
                            }
                            break
                        }
                        self.errorMessage = PlayerError.loadFailed(message).userFacingDescription
                        self.updatePlaybackState(.failed(.loadFailed(message)))
                    case .unknown:
                        print("[Player] AVPlayerItem status: unknown")
                    @unknown default:
                        break
                    }
                }
            }

            // End of playback
            if let existing = itemDidPlayToEndObserver {
                NotificationCenter.default.removeObserver(existing)
            }
            itemDidPlayToEndObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updatePlaybackState(.ended)
                }
            }
        }

        // Time updates (every 0.5s)
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        // Remedia: the tick's work runs in the tick, not a Task a turn later.
        let observer = player.addPeriodicTimeObserver(forInterval: interval, queue: .main, using: timeTick())
        timeObserver = observer
        _timeObserverForCleanup = observer
    }

    /// Remedia: the `hls` route's periodic time observer. Its queue is `.main`, so the work runs
    /// synchronously on the tick (`MainActor.assumeIsolated` stops the app if it is ever handed
    /// another queue). Not private, so a test can call the very closure AVPlayer is given.
    func timeTick() -> @Sendable (CMTime) -> Void {
        { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.currentTime = time.seconds
                self.checkMarkers(at: time.seconds)
                self.tickReplayWindow(at: time.seconds)
                self.applyContentFilter(at: time.seconds)
            }
        }
    }

    /// Tear down AVPlayer observers.
    private func teardownAVPlayerObservers() {
        rateObservation?.invalidate()
        rateObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let itemDidPlayToEndObserver {
            NotificationCenter.default.removeObserver(itemDidPlayToEndObserver)
        }
        itemDidPlayToEndObserver = nil
    }

    /// Update playback state with side effects (controls, screensaver, post-video).
    /// When the current session last entered `.buffering`, for measuring how
    /// long a mid-playback stall lasted. nil while not buffering.
    private var bufferingStartedAt: Date?

    private func updatePlaybackState(_ state: UniversalPlaybackState) {
        rescue.note(state)  // Remedia
        recordStallTransition(from: playbackState, to: state)
        trackQualityStall(from: playbackState, to: state)
        playbackState = state
        isBuffering = state == .buffering
        switch state {
        case .playing: diagnostics.noteStarted()
        case .ended: diagnostics.noteEnd(.ended, position: currentTime)
        case .failed(let error):
            diagnostics.noteError("failed: \(error)")
            PerfPlayStart.end("failed")   // Remedia: a start that failed closes its PlayToFirstFrame interval
        default: break
        }

        if state == .playing {
            // Not while swapping: the reused player's CurrentValueSubject
            // replays the OUTGOING episode's `.playing` into the re-bind, and
            // taking that as "the new item started" would re-arm the funnel for
            // the old stream's EOF.
            // Remedia: the first frame closes the PlayToFirstFrame interval, with its route.
            if !isSwappingItem, !currentItemHasStarted { PerfPlayStart.end(activeRoute?.description ?? "unknown") }
            if !isSwappingItem { currentItemHasStarted = true }
            startControlsHideTimer()
            UIApplication.shared.isIdleTimerDisabled = true
            cancelPausedPosterTimer()
        } else {
            controlsTimer?.invalidate()
            if state == .paused || state == .ended || state == .idle {
                UIApplication.shared.isIdleTimerDisabled = false
            }
            if state == .paused {
                startPausedPosterTimer()
                // Every pause path funnels through here, so this is the one
                // place that reliably disarms the stall watchdog when the user
                // stops asking for playback.
                cancelAetherStallWatchdog()
            } else {
                cancelPausedPosterTimer()
            }
        }

        if state == .ended, currentItemHasStarted {
            Task { await finishPlayback() }
        }
    }

    /// Measure mid-playback rebuffering. A stall that the user waits through
    /// leaves no Sentry signal today unless it escalates to a watchdog hang;
    /// this drops a breadcrumb on buffering-exit carrying how long we stalled
    /// and at what position, so the trail before a later hang/crash shows
    /// whether playback was starving. Startup buffering (position ~0) is already
    /// covered by PlaybackDiagnostics' timeline, so it's skipped here.
    private func recordStallTransition(from previous: UniversalPlaybackState, to next: UniversalPlaybackState) {
        if next == .buffering, previous != .buffering {
            bufferingStartedAt = Date()
            return
        }
        guard previous == .buffering, next != .buffering, let startedAt = bufferingStartedAt else { return }
        bufferingStartedAt = nil

        let stallSeconds = Date().timeIntervalSince(startedAt)
        // Only report mid-playback stalls worth looking at; ignore startup and
        // sub-second rebuffers that are just normal pipeline breathing.
        guard currentTime > 1, stallSeconds >= 2 else { return }
        diagnostics.noteStall(seconds: stallSeconds)

        let crumb = Breadcrumb(level: stallSeconds >= 10 ? .warning : .info, category: "playback_stall")
        crumb.message = String(format: "Rebuffered %.1fs at %.0fs", stallSeconds, currentTime)
        crumb.data = [
            "stall_seconds": stallSeconds,
            "position_seconds": currentTime,
            "resolved_to": next.appHangLabel,
            "route": activeRoute?.description.lowercased() ?? "unknown"
        ]
        SentryBridge.addBreadcrumb(crumb)
    }

    // MARK: - Computed Properties

    var isPlaying: Bool {
        if let ap = aetherPlayer {
            return ap.isPlaying
        }
        return (player?.rate ?? 0) > 0
    }

    /// Log the selection decision to Sentry for debugging DV routing.
    private func addPlaybackSelectionBreadcrumb(reason: String) {
        let videoStreams = metadata.Media?.first?.Part?.first?.Stream?.filter { $0.isVideo } ?? []
        let dvStream = videoStreams.first { ($0.DOVIProfile != nil) || ($0.DOVIPresent == true) }
        let audioStream = metadata.Media?.first?.Part?.first?.Stream?.first(where: { $0.isAudio })
        let breadcrumb = Breadcrumb(level: .info, category: "playback.selection")
        breadcrumb.message = "Playback selection (\(reason))"
        breadcrumb.data = [
            "player": "avplayer",
            "has_dv": metadata.hasDolbyVision,
            "dv_profile": dvStream?.DOVIProfile ?? -1,
            "dv_bl_compat": dvStream?.DOVIBLCompatID ?? -1,
            "video_codec_id": dvStream?.codecID ?? "unknown",
            "video_codec": dvStream?.codec ?? "unknown",
            "audio_codec": audioStream?.codec ?? "unknown",
            "container": metadata.Media?.first?.container ?? "unknown",
            "allow_audio_direct_stream": Self.isAudioDirectStreamCapable(metadata)
        ]
        SentrySDK.addBreadcrumb(breadcrumb)
    }

    // MARK: - Playback Controls

    func retryPlayback() async {
        // Reset error state and retry
        errorMessage = nil
        playbackState = .loading
        hasAttemptedRemediaHLSFallback = false
        isAttemptingRemediaHLSFallback = false

        // Stop existing player before retrying
        stopPlayback()
        resetPreparedStreamContext()

        await startPlayback()
    }

    func startPlayback() async {
        let seasonPoster = Task { await fetchSeasonPosterIfNeeded() }
        // Arm the local content filter for this item: reload settings, restore
        // any cached filter list, then refresh it and read the subtitle file.
        contentFilter.beginItem(contentFilterItem())
        heardWords = SpokenWordStore()
        // A purged or never-finished speech model downloads again.
        if contentFilter.isEnabled { SpeechModelStore.shared.prepare() }

        // Season/show poster for Now Playing artwork (episodes)
        // Remedia: not waited for. It feeds only the artwork of the item's external metadata, which nothing on
        // the Apple TV shows (Now Playing loads its own), and an episode's start waited for its download.
        _ = seasonPoster

        // Resolve the title logo for the pause screen.
        fetchTitleLogoIfNeeded()

        // Aether is the only VOD engine; ContentRouter.plan() emits the
        // .aether route (or an AVPlayer fallback route) and
        // startAVPlayerPlayback() drives both.
        await startAVPlayerPlayback()
    }

    // MARK: - AVPlayer Startup

    private func startAVPlayerPlayback() async {
        await ensureStreamURLPrepared()

        guard let url = streamURL else {
            errorMessage = String(localized: "No stream URL available")
            playbackState = .failed(.invalidURL)
            return
        }
        hasAttemptedRemediaHLSFallback = false
        isAttemptingRemediaHLSFallback = false

        addPlaybackSelectionBreadcrumb(reason: "startAVPlayerPlayback")

        do {
            // Aether drives AVDisplayManager.preferredDisplayCriteria
            // itself, synchronously before AVPlayer.replaceCurrentItem, so
            // the app's DisplayCriteriaManager stands down here to avoid
            // two writers fighting over the panel-mode handshake.

            guard let plan = playbackPlan else { throw PlayerError.loadFailed("No playback plan") }
            try await startWithFallback(plan: plan, startTime: startOffset)

            if let ap = aetherPlayer {
                // Aether kicks playback through its own internal AVPlayer;
                // the view model's `player` is nil on this path. Just call play()
                // on the adapter and let Aether's state machine drive.
                print("[Aether] play() — adapter")
                ap.play()
            } else {
                let itemStatus = player?.currentItem?.status.rawValue ?? -1
                let bufferEmpty = player?.currentItem?.isPlaybackBufferEmpty ?? true
                let bufferFull = player?.currentItem?.isPlaybackBufferFull ?? false
                let likelyKeepUp = player?.currentItem?.isPlaybackLikelyToKeepUp ?? false
                print("[Player] play() — status=\(itemStatus) bufferEmpty=\(bufferEmpty) bufferFull=\(bufferFull) likelyKeepUp=\(likelyKeepUp)")
                player?.play()
            }

            if let dur = player?.currentItem?.duration.seconds, dur.isFinite {
                self.duration = dur
            }
            updateTrackLists()
            startControlsHideTimer()
        } catch {
            let technicalError = error.localizedDescription
            if let playerError = error as? PlayerError {
                errorMessage = playerError.userFacingDescription
            } else {
                errorMessage = String(localized: "Something went wrong during playback. Please try again.")
            }
            playbackState = .failed(.loadFailed(technicalError))

            // Route through PlaybackDiagnostics so this carries the media
            // fingerprint, the startup timeline, and any earlier primary-route
            // failure. The old inline capture reported the media title but not
            // the codec, and knew nothing about a prior Aether failure.
            diagnostics.step("avplayer_start_failed", detail: technicalError)
            diagnostics.capture(error, event: "avplayer_start_failed", extraTags: [
                "player_type": "avplayer"
            ])
        }
    }

    private func classifyDirectPlayFailure(_ error: Error) -> DirectPlayFailureKind {
        if let playerError = error as? PlayerError {
            switch playerError {
            case .codecUnsupported:
                return .unsupportedCodec
            case .networkError:
                return .network
            case .loadFailed(let message):
                let lower = message.lowercased()
                if lower.contains("unsupported codec") { return .unsupportedCodec }
                if lower.contains("open input") || lower.contains("stream info") ||
                    lower.contains("no codec parameters") || lower.contains("invalid stream") {
                    return .demuxInit
                }
                if lower.contains("formatdescription") || lower.contains("samplebuffer") ||
                    lower.contains("decoder") || lower.contains("decode") {
                    return .decodeInit
                }
                return .runtimeFatal
            case .invalidURL:
                return .demuxInit
            case .unknown:
                return .unknown
            case .engineFailure(let kind, _):
                // The engine already classified this. Everything below is the
                // guess we make when nobody did.
                return DirectPlayFailureKind(engineKind: kind)
            }
        }

        let lower = error.localizedDescription.lowercased()
        if lower.contains("network") || lower.contains("timed out") || lower.contains("connection") {
            return .network
        }
        if lower.contains("unsupported codec") {
            return .unsupportedCodec
        }
        return .unknown
    }

    func planHasHLSFallback(_ plan: PlaybackPlan?) -> Bool {
        guard let plan else { return false }
        return plan.fallbacks.contains { route in
            if case .hls = route { return true }
            return false
        }
    }

    private func shouldAttemptRemediaFallbackOnItemFailure() -> Bool {
        guard planHasHLSFallback(playbackPlan) else { return false }
        guard !hasAttemptedRemediaHLSFallback, !isAttemptingRemediaHLSFallback else { return false }
        return streamURL != nil
    }

    /// Wait for AVPlayerItem status to leave `.unknown` during startup.
    /// Returns true when ready, false on timeout/failed/missing item.
    private func waitForCurrentItemReady(timeout: TimeInterval) async -> Bool {
        guard let item = player?.currentItem else {
            print("[Player] waitReady: no currentItem")
            return false
        }

        // Already ready
        if item.status == .readyToPlay { return true }
        if item.status == .failed { return false }

        // Use KVO continuation — wakes immediately when status changes, no polling
        return await withCheckedContinuation { continuation in
            let wait = ReadyWait(continuation)
            @Sendable func resume(with value: Bool) { wait.resume(value) }

            let observation = item.observe(\.status, options: [.new]) { @Sendable item, _ in
                switch item.status {
                case .readyToPlay:
                    print("[Player] waitReady: readyToPlay")
                    resume(with: true)
                case .failed:
                    print("[Player] waitReady: FAILED — \(item.error?.localizedDescription ?? "unknown")")
                    resume(with: false)
                default:
                    break
                }
            }

            let timeoutTask = Task {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                let s = item.status.rawValue
                print("[Player] waitReady: TIMEOUT after \(Int(timeout))s — status=\(s) bufEmpty=\(item.isPlaybackBufferEmpty) keepUp=\(item.isPlaybackLikelyToKeepUp)")
                resume(with: false)
            }
            wait.hold(observation, timeoutTask)
        }
    }

    /// Load content using the appropriate path from the playback plan.
    ///
    /// Two paths:
    /// 1. **Aether** — the engine demuxes the direct-play URL itself
    /// 2. **HLS** — AVPlayer opens the server's conversion (primary when the
    ///    server would not direct play; fallback after an Aether failure)
    private func startWithFallback(plan: PlaybackPlan, startTime: TimeInterval?) async throws {
        stallTracker.noteSeekOrLoad(at: Date())
        defer { stallTracker.noteSeekOrLoad(at: Date()) }
        switch plan.primary {
        case .hls:
            // Up Next can move a session from the file to a transcode.
            releaseAetherPlayer()
            guard let hlsURL = streamURL else {
                throw PlayerError.loadFailed("Unable to build HLS URL")
            }

            // Overlaps the wait for the transcode to start.
            let chapterImages = Task { await loadChapterThumbnailsForHLS() }
            let transcodeReady = await waitForHLSTranscodeReady(url: hlsURL, headers: streamHeaders)
            if !transcodeReady {
                // HLS as the PRIMARY route (no direct-play URL existed), not a
                // fallback. Tagged separately from `fallback_preflight_failed`
                // so the two don't grind together in one Sentry issue: this one
                // means the server is slow, that one means Aether ALSO broke.
                let error = PlayerError.loadFailed("HLS transcode session failed to start")
                diagnostics.step("hls_primary_preflight_failed")
                diagnostics.capture(error, event: "primary_preflight_failed", extraTags: [
                    "player_type": "avplayer"
                ])
                throw error
            }

            await chapterImages.value
            try loadAVPlayer(url: hlsURL, headers: streamHeaders)

            if let startTime, startTime > 0 {
                await player?.seek(to: CMTime(seconds: startTime, preferredTimescale: 600))
            }

        case .aether(let url, let headers):
            let aetherURL = streamURL ?? url
            let aetherHeaders = streamHeaders.isEmpty ? (headers ?? [:]) : streamHeaders
            // And from a transcode back to the file.
            releaseAVPlayer()
            do {
                let ap = aetherPlayer ?? AetherPlayer()
                aetherPlayer = ap
                ap.playbackRate = playbackSpeed
                // A load drops the engine's selection; the unseen read is chosen again from its tracks.
                aetherSubtitleModel.update(cues: [])
                silentSubtitleTrackId = nil
                aetherLoadReturned = false
                rescue = RemediaPlaybackRescue(startTime: startTime ?? 0, soundRemade: remakesSound)  // Remedia
                bindAetherPublishers(ap)
                playbackLog.follow(changed: ap.remediaPlayingChanged) { [weak ap] in ap?.remediaPlaying }  // Remedia
                // Feed title/artwork/description to Aether's internal AVPlayerItem
                // (it makes its own item, so our native-path externalMetadata never
                // reaches it). Set before load so Aether stashes + replays it.
                ap.setExternalMetadata(buildExternalMetadata())
                // Raced against a deadline: a load that never returns never
                // throws, so without one the HLS fallback never fires.
                // Remedia: and run once more with the sound made again, when the engine fails on
                // a file it could open (`loadRemakingSound`).
                try await loadRemakingSound(
                    ap,
                    url: aetherURL,
                    headers: aetherHeaders,
                    startTime: startTime
                )
                aetherLoadReturned = true
                // An item with no subtitles publishes nothing to replace the last item's list.
                if ap.subtitleTracks.isEmpty { subtitleTracks = [] }
                // Adopts the engine's own selection, then starts the unseen read if there is none.
                updateTrackLists()
                preferRealSubtitlesOverGenerated()
                fallBackToGeneratedSubtitles()
            } catch {
                // Cancellation is not a failure: return, since a rethrow fires a
                // second failure event. The deadline error is not a cancellation
                // and must get past this guard to reach the fallback.
                if isCancellationError(error) || Task.isCancelled { return }
                let kind = classifyDirectPlayFailure(error)
                // Record the original Aether failure first, so a failed fallback
                // cannot hide it.
                diagnostics.recordPrimaryFailure(
                    error,
                    kind: kind,
                    route: "aether",
                    engineKind: (error as? PlayerError)?.engineKind,
                    engineUnderlying: aetherPlayer?.lastEngineErrorUnderlying
                )
                // Not awaited: nothing may delay the HLS fallback.
                probeStreamBodyForDiagnostics(
                    url: aetherURL,
                    headers: aetherHeaders,
                    error: error,
                    kind: kind
                )
                guard planHasHLSFallback(plan) else { throw error }
                // Separate reasons so a hang and a thrown error stay separate issues.
                let reason = error is AetherLoadTimeoutPolicy.TimedOut
                    ? AetherLoadTimeoutPolicy.fallbackReason
                    : "aether_startup_load_failed"
                try await attemptRemediaHLSFallback(
                    resumeTime: startTime ?? 0,
                    reason: reason,
                    failureKind: kind
                )
                return
            }
            // Video-only: the engine has no way to carry this audio, and the server does.
            if aetherPlayer?.audioIsDropped == true, planHasHLSFallback(plan) {
                try await attemptRemediaHLSFallback(
                    resumeTime: startTime ?? 0,
                    reason: "aether_audio_dropped",
                    failureKind: .unsupportedCodec
                )
            }
        }
    }

    /// Run `AetherPlayer.load` with a deadline, throwing
    /// `AetherLoadTimeoutPolicy.TimedOut` if the engine does not return in time.
    ///
    /// The task group reaps the losing child before returning. Engine teardown on
    /// timeout is left to `attemptRemediaHLSFallback`.
    private func runAetherLoadWithDeadline(
        _ ap: AetherPlayer,
        url: URL,
        headers: [String: String],
        startTime: TimeInterval?
    ) async throws {
        let deadline = AetherLoadTimeoutPolicy.startupLoadDeadline
        let hints = aetherSubtitleLanguageHintsByStreamIndex()
        let audioLanguages = aetherPreferredAudioLanguages()
        let subtitleLanguages = aetherPreferredSubtitleLanguages()
        let externalSubtitles = aetherExternalSubtitles()

        try await AetherLoadTimeoutPolicy.run(within: deadline, late: {
            DiagLog.error(.playback, "Aether load exceeded \(Int(deadline))s deadline, falling back to HLS")
        }) {
            try await ap.load(
                url: url,
                headers: headers,
                startTime: startTime,
                subtitleLanguageHintsByStreamIndex: hints,
                preferredAudioLanguages: audioLanguages,
                preferredSubtitleLanguages: subtitleLanguages,
                externalSubtitles: externalSubtitles
            )
        }
    }

    /// Remedia: a title's load. The engine can report a failure and still return from `load`:
    /// thrown here, it goes the way of a load that failed. And a file the engine fails on before
    /// its first frame, though it could open it, is loaded once more with its sound made again,
    /// before anything is asked of the server (`RemediaPlaybackRescue.remakesSound`).
    private func loadRemakingSound(_ ap: AetherPlayer, url: URL, headers: [String: String],
                                   startTime: TimeInterval?) async throws {
        ap.remakesSound = remakesSound
        do {
            try await runAetherLoadWithDeadline(ap, url: url, headers: headers, startTime: startTime)
            if let failure = rescue.loadReturned() { throw failure }
        } catch {
            // Not for a player that was let go while it loaded: nothing is waiting for it.
            guard !isCancellationError(error), !Task.isCancelled, aetherPlayer === ap,
                  RemediaPlaybackRescue.remakesSound(after: error, alreadyRemade: remakesSound) else { throw error }
            noteSoundRemade(after: error)
            ap.remakesSound = true
            rescue = RemediaPlaybackRescue(startTime: startTime ?? 0, soundRemade: true)
            try await runAetherLoadWithDeadline(ap, url: url, headers: headers, startTime: startTime)
            if let failure = rescue.loadReturned() { throw failure }
        }
    }

    /// Remedia: from here this title, and the rest of its show, load with the sound made again.
    private func noteSoundRemade(after error: Error) {
        remadeSoundFor = soundKey
        cancelAetherStallWatchdog()
        let kind = (error as? PlayerError)?.engineKind ?? "unknown"
        DiagLog.error(.playback, "Engine failed before the first frame (\(kind)): loading again with the sound made again")
        diagnostics.step("aether_remakes_sound", detail: "after=\(kind)")
    }

    /// External (sidecar) subtitle streams, registered with the engine at load.
    /// Order matches metadata stream order, which `TrackMerge` pairs on.
    func aetherExternalSubtitles() -> [AetherPlayer.SidecarSubtitle] {
        // A provider's sidecars are its external tracks, in source order (the
        // order the shim's subtitle streams carry, which TrackMerge pairs on).
        // Their URLs are absolute and carry the provider's own auth.
        switch source {
        case .provider(let playback):
            return playback.stream.source.subtitleTracks.filter { !$0.isEmbedded }.compactMap { track in
                guard let url = track.externalURL else { return nil }
                return AetherPlayer.SidecarSubtitle(
                    url: url,
                    name: track.extendedTitle ?? track.title,
                    language: track.language,
                    isForced: track.isForced,
                    isHearingImpaired: track.isHearingImpaired,
                    isDefault: track.isDefault,
                    formatHint: track.codec
                )
            }
        }
    }

    private func aetherSubtitleLanguageHintsByStreamIndex() -> [Int: String] {
        guard let streams = metadata.Media?.first?.Part?.first?.Stream else { return [:] }

        var hints: [Int: String] = [:]
        for stream in streams where stream.isSubtitle {
            guard let index = stream.index else { continue }
            let language = [stream.languageTag, stream.languageCode, stream.language]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty })
            if let language {
                hints[index] = language
            }
        }
        return hints
    }

    private func aetherPreferredAudioLanguages() -> [String] {
        var languages: [String] = []

        if let id = initialAudioTrackId,
           let track = serverAudioTracksFromMetadata().first(where: { $0.id == id }) {
            languages.append(contentsOf: languageCandidates(for: track))
        }

        if let id = serverChosenAudioStreamId,
           let track = serverAudioTracksFromMetadata().first(where: { $0.id == id }) {
            languages.append(contentsOf: languageCandidates(for: track))
        }

        let audioIntent = showAudioIntent
        if audioIntent.language != TrackLanguage.original {
            languages.append(audioIntent.language)
        } else if let main = TrackIntentResolver.resolveAudio(intent: audioIntent, in: serverAudioTracksFromMetadata()) {
            languages.append(contentsOf: languageCandidates(for: main))
        }

        if let selected = serverAudioTracksFromMetadata().first(where: { $0.isDefault }) {
            languages.append(contentsOf: languageCandidates(for: selected))
        }

        return uniqueNonEmpty(languages)
    }

    private func aetherPreferredSubtitleLanguages() -> [String] {
        var languages: [String] = []

        switch initialSubtitleSelection {
        case .track(let id):
            if let track = serverSubtitleTracksFromMetadata().first(where: { $0.id == id }) {
                languages.append(contentsOf: languageCandidates(for: track))
            }
        case .off:
            return []
        case .auto:
            break
        }

        switch showSubtitleIntent {
        case let .track(language, _, _, _) where !language.isEmpty:
            languages.append(language)
        case .off:
            break
        case .foreignAudio:
            let audio = TrackIntentResolver.resolveAudio(intent: showAudioIntent,
                                                         in: serverAudioTracksFromMetadata())
            if let track = TrackIntentResolver.resolveSubtitle(
                intent: showSubtitleIntent, in: serverSubtitleTracksFromMetadata(),
                audioLanguage: audio?.languageCode ?? audio?.language) {
                languages.append(contentsOf: languageCandidates(for: track))
            }
        case .track:
            // An intent with no usable language: fall back to the file's
            // forced/default subtitle stream.
            if let selected = serverSubtitleTracksFromMetadata()
                .first(where: { $0.isForced || $0.isDefault }) {
                languages.append(contentsOf: languageCandidates(for: selected))
            }
        }

        return uniqueNonEmpty(languages)
    }

    private func languageCandidates(for track: MediaTrack) -> [String] {
        [track.languageCode, track.language]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private func uniqueNonEmpty(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in values {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    /// Subscribe to Aether's player surface so the view model's
    /// universal state (playbackState, currentTime, errors) mirrors the
    /// engine. Called whenever a fresh AetherPlayer is created in
    /// startWithFallback.
    private func bindAetherPublishers(_ player: AetherPlayer) {
        // Same instance on a next-episode swap, so drop the previous bind
        // before adding this one.
        aetherCancellables.removeAll()
        player.playbackStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self else { return }
                // Remedia: a failure before the first frame goes to the server's conversion, once.
                if case .failed(let failure) = state, self.rescues(failure, reportedBy: player) { return }
                // `.ended` goes through `updatePlaybackState` so the end funnel runs.
                if state == .ended {
                    self.updatePlaybackState(.ended)
                } else if state == .playing, player.isBuffering {
                    self.updatePlaybackState(.buffering)
                } else {
                    self.updatePlaybackState(state)
                }
                // Load the Up Next panel list once playback starts. The aether
                // route never publishes a backing AVPlayer, so this can't hang
                // off `$currentAVPlayer` (that path serves the hls route only).
                // Driven off `.playing` — the decode-backend-independent signal.
                if state == .playing, !self.upNextEpisodesLoaded {
                    self.upNextEpisodesLoaded = true
                    Task { await self.loadUpNextEpisodes() }
                }
            }
            .store(in: &aetherCancellables)

        // Ids are monotonic per engine instance, so a fresh player starts over.
        seekHold = SeekHoldLogic()
        inFlightRelativeSeekTarget = nil
        seekGeneration += 1
        player.seekEvents
            .receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                guard let self else { return }
                if let time = self.seekHold.apply(event) {
                    self.currentTime = time
                }
            }
            .store(in: &aetherCancellables)

        player.timePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] time in
                guard let self else { return }
                // A tick that predates the landing reports the position the
                // picture has already left: it would snap the rail back to
                // where the seek started, and hand markers and the content
                // filter a stale playhead to act on.
                guard !self.seekHold.isHolding else { return }
                self.currentTime = time
                // Drive marker handling for Aether (skip intro/credits/ad buttons,
                // auto-skip, and the credits-marker post-video trigger).
                // Mirrors the AVPlayer periodic observer (~line 979). Aether
                // ticks at 0.1s (native host)
                // or 0.25s (software host), both finer than checkMarkers' ~0.5s
                // assumption, so no throttle change is needed.
                self.checkMarkers(at: time)
                self.tickReplayWindow(at: time)
                self.applyContentFilter(at: time)
            }
            .store(in: &aetherCancellables)

        player.durationPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] dur in
                if dur > 0 { self?.duration = dur }
            }
            .store(in: &aetherCancellables)

        player.errorPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] err in
                self?.errorMessage = err.userFacingDescription
            }
            .store(in: &aetherCancellables)

        // Subtitle overlay feed: Aether decodes cues (text and PGS/DVB
        // bitmap) and publishes them; the host renders via
        // CaptionOverlayView driven by this model. sourceTime shares
        // the engine clock tick so cue lookup can't drift from playback.
        // A reused player replays the last item's cues on subscribe.
        player.$subtitleCues
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] cues in
                guard let self else { return }
                self.engineCues = cues
                if !self.showsGeneratedSubtitles { self.aetherSubtitleModel.update(cues: cues) }
            }
            .store(in: &aetherCancellables)

        player.$assTrack
            .receive(on: DispatchQueue.main)
            .sink { [weak self] track in self?.assTrack = track }
            .store(in: &aetherCancellables)

        // Mirrored onto the view model because AetherPlayer is not an
        // ObservableObject: a SwiftUI view reading `aetherPlayer.videoSize`
        // directly would never re-render, since `$aetherPlayer` only fires
        // when the PLAYER changes, not its properties.
        player.$videoSize
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] size in
                self?.videoSize = size
            }
            .store(in: &aetherCancellables)

        player.$sourceTime
            .receive(on: DispatchQueue.main)
            .sink { [weak self] t in
                self?.aetherSubtitleModel.sourceTime = t
            }
            .store(in: &aetherCancellables)

        // Up Next early resolve. The playhead must know the next episode
        // BEFORE the credits marker so the overlay can present without a
        // fetch stall. Guarded to run once per episode; the publisher
        // re-emits on every Aether AVPlayer swap.
        player.$currentAVPlayer
            .receive(on: DispatchQueue.main)
            .sink { [weak self] avp in
                guard let self, avp != nil else { return }  // hls route (AVPlayer-backed) only
                Task { await self.resolveNextEpisodeEarlyIfNeeded() }
            }
            .store(in: &aetherCancellables)

        // Engine track lists. Both funnel through updateTrackLists(), which
        // merges them with the server's streams into ONE list per type (engine index
        // as the id, the server's forced/SDH/commentary labels folded on). Either
        // side can arrive first, so the merge re-runs on each.
        // A reused player replays the outgoing item's value; the load publishes this item's.
        player.$audioTracks
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tracks in
                guard let self, !tracks.isEmpty else { return }
                self.updateTrackLists()
            }
            .store(in: &aetherCancellables)

        player.$subtitleTracks
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tracks in
                guard let self, !tracks.isEmpty else { return }
                self.updateTrackLists()
            }
            .store(in: &aetherCancellables)

        player.$activeAudioTrackId
            .receive(on: DispatchQueue.main)
            .sink { [weak self] id in
                guard let self, let id else { return }
                self.currentAudioTrackId = id
            }
            .store(in: &aetherCancellables)

        player.$activeSubtitleTrackId
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] id in
                // Ignore engine nil: the engine clears it transiently while it
                // rebuilds the pipeline. A user turn-off does not come through here.
                // A track read unseen for the content filter is not the user's pick.
                guard let self, let id, self.silentSubtitleTrackId == nil else { return }
                // Remedia: a track the engine has since left is old news, not a pick to take up.
                guard id == self.aetherPlayer?.subtitleTrackIdNow else { return }
                // Generated subtitles are not an engine track: an engine re-activation (after a reload) is undone, not adopted.
                if self.showsGeneratedSubtitles {
                    self.aetherPlayer?.selectSubtitleTrack(id: nil)
                    return
                }
                // Track ids ARE engine indices on this route (see TrackMerge) —
                // the engine's active index needs no translation.
                self.currentSubtitleTrackId = id
            }
            .store(in: &aetherCancellables)

        player.$isBuffering
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak player] buffering in
                guard let self, let player else { return }
                self.handleAetherBufferingChanged(buffering, player: player)
            }
            .store(in: &aetherCancellables)
    }

    // MARK: - AVPlayer Creation

    /// Create an AVPlayer for a URL (the server's conversion).
    private func loadAVPlayer(url: URL, headers: [String: String]?) throws {
        teardownAVPlayerObservers()
        player?.pause()

        var options: [String: Any] = [:]
        if let headers, !headers.isEmpty {
            options["AVURLAssetHTTPHeaderFieldsKey"] = headers
        }
        let asset = AVURLAsset(url: url, options: options)

        let item = AVPlayerItem(asset: asset)

        // Feed metadata to AVPlayerViewController (info panel + Now Playing)
        item.externalMetadata = buildExternalMetadata()
        if let markers = buildNavigationMarkers() {
            item.navigationMarkerGroups = markers
        }

        if let existing = player {
            existing.replaceCurrentItem(with: item)
        } else {
            let newPlayer = AVPlayer(playerItem: item)
            newPlayer.defaultRate = playbackSpeed
            player = newPlayer
            _playerForCleanup = newPlayer
        }

        setupAVPlayerObservers()
        updatePlaybackState(.loading)
    }

    // MARK: - AVPlayerItem Metadata

    /// Build external metadata for AVPlayerViewController info panel and Now Playing.
    private func buildExternalMetadata() -> [AVMetadataItem] {
        var items: [AVMetadataItem] = []

        // Title
        let displayTitle: String
        if metadata.type == "episode" {
            let seasonNum = metadata.parentIndex ?? 0
            let episodeNum = metadata.index ?? 0
            let epTitle = metadata.title ?? ""
            displayTitle = String(localized: "S\(seasonNum) E\(episodeNum) · \(epTitle)")
        } else {
            displayTitle = metadata.title ?? ""
        }
        items.append(makeMetadataItem(.commonIdentifierTitle, value: displayTitle))

        // Show name (for episodes)
        if metadata.type == "episode", let showName = metadata.grandparentTitle {
            items.append(makeMetadataItem(
                .iTunesMetadataTrackSubTitle,
                value: showName
            ))
        }

        // Description
        if let summary = metadata.summary {
            items.append(makeMetadataItem(.commonIdentifierDescription, value: summary))
        }

        // Genre
        if let genres = metadata.Genre, !genres.isEmpty {
            let genreString = genres.compactMap(\.tag).joined(separator: ", ")
            if !genreString.isEmpty {
                items.append(makeMetadataItem(.quickTimeMetadataGenre, value: genreString))
            }
        }

        // Content rating
        if let rating = metadata.displayContentRating {
            items.append(makeMetadataItem(
                .iTunesMetadataContentRating,
                value: rating
            ))
        }

        // Year. commonIdentifierCreationDate is a DATE-typed key; passing a
        // bare "2025" string makes AVKit misparse it (it rendered a wrong
        // year, e.g. 2042). Hand it a real Date (Jan 1 of the year).
        if let year = metadata.year {
            var comps = DateComponents()
            comps.year = year
            comps.month = 1
            comps.day = 1
            if let date = Calendar(identifier: .gregorian).date(from: comps) {
                items.append(makeMetadataItem(.commonIdentifierCreationDate, value: date as NSDate))
            }
        }

        // Artwork — for episodes use season/show poster, for movies use poster/backdrop
        if let image = nowPlayingArtwork(),
           let jpegData = image.jpegData(compressionQuality: 0.85) {
            items.append(makeMetadataItem(.commonIdentifierArtwork, value: jpegData))
        }

        // Audio format description — helps AVPlayerViewController label the audio track
        let audioDesc = buildAudioDescription()
        if !audioDesc.isEmpty {
            items.append(makeMetadataItem(
                .quickTimeMetadataInformation,
                value: audioDesc
            ))
        }

        return items
    }

    /// Select the best artwork image for Now Playing.
    /// Episodes: season poster → show poster → episode thumb → backdrop
    /// Movies: poster (thumb) → backdrop
    private func nowPlayingArtwork() -> UIImage? {
        if metadata.type == "episode" || isLaterQueueItem {
            // Prefer season/show poster over episode screenshot for Now Playing
            if let poster = seasonPosterImage { return poster }
        }
        // The loading images are the first playlist entry's.
        return isLaterQueueItem ? nil : loadingThumbImage ?? loadingArtImage
    }

    /// A playlist item after the first: the swap replaced it, the loading images stayed.
    private var isLaterQueueItem: Bool { playQueue != nil && itemGeneration > 0 }

    /// Remedia: the loading screen's backdrop, when it comes after the player has opened (`RemediaLoadingArt`).
    func remediaLoadingArt(arrived art: UIImage?) {
        if loadingArtImage == nil, let art { loadingArtImage = art }
    }

    /// Fetch the season or show poster for episode Now Playing artwork.
    /// Called before building external metadata so the image is ready.
    private func fetchSeasonPosterIfNeeded() async {
        let isEpisode = metadata.type == "episode"
        guard isEpisode || isLaterQueueItem else { return }
        // Never show the outgoing playlist item's poster.
        if isLaterQueueItem { seasonPosterImage = nil }

        // Try season poster first, then show poster; a later playlist movie uses its own
        let posterURL = artworkURL { isEpisode ? $0.item.parentArtwork?.poster ?? $0.item.grandparentArtwork?.poster
            : $0.item.artwork.poster }
        guard let url = posterURL else { return }

        let generation = itemGeneration
        guard let image = await ImageCacheManager.shared.image(for: url),
              generation == itemGeneration else { return }
        seasonPosterImage = image
    }

    /// Resolve the title logo for the pause screen:
    /// prefer the server's logo (same precedence as the home hero and media
    /// detail chrome), falling back to TMDB's images API via `TMDBLogoCache`
    /// when the server has none. Cancels any
    /// in-flight resolve from a previous item so an episode swap can't
    /// stomp the new item's result with a stale one.
    private func fetchTitleLogoIfNeeded() {
        titleLogoResolveTask?.cancel()
        titleLogoImage = nil

        if let url = artworkURL({ $0.item.artwork.logo ?? $0.item.grandparentArtwork?.logo }) {
            titleLogoResolveTask = Task { [weak self] in
                guard let image = await ImageCacheManager.shared.image(for: url) else { return }
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, !Task.isCancelled else { return }
                    self.titleLogoImage = image
                }
            }
            return
        }

        // Remedia: a logo the title does not carry could only come from the backend. With none nothing is
        // asked: for a Jellyfin episode the look began by asking the server for its whole series.
        guard RemediaScope.backend else { return }

        // TMDB-mapped items (or episodes, which carry no logo of their own —
        // fall back to the parent show's tmdbId) resolve via the shared cache.
        // A provider episode's own ids are the episode's, so it asks for its show's.
        let providerEpisode = providerEpisode
        let knownTmdbID = providerEpisode == nil
            ? metadata.tmdbId ?? metadata.parentShowTmdbId ?? metadata.showTmdbId
            : nil
        guard providerEpisode != nil || knownTmdbID != nil else { return }
        let type: TMDBMediaType = metadata.type == "movie" ? .movie : .tv
        titleLogoResolveTask = Task { [weak self] in
            var tmdbID = knownTmdbID
            if let providerEpisode { tmdbID = await self?.providerShowTmdbID(providerEpisode) }
            guard let tmdbID, !Task.isCancelled,
                  let url = await TMDBLogoCache.shared.logoURL(tmdbId: tmdbID, type: type) else { return }
            guard !Task.isCancelled else { return }
            guard let image = await ImageCacheManager.shared.image(for: url) else { return }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, !Task.isCancelled else { return }
                self.titleLogoImage = image
            }
        }
    }

    /// Build a human-readable audio description from metadata.
    private func buildAudioDescription() -> String {
        let codec = metadata.Media?.first?.audioCodec?.uppercased() ?? ""
        let channels = metadata.Media?.first?.audioChannels ?? 0

        guard !codec.isEmpty else { return "" }

        let codecName: String
        switch codec {
        case "EAC3", "EC-3": codecName = "Dolby Digital+"
        case "AC3": codecName = "Dolby Digital"
        case "AAC": codecName = "AAC"
        case "DTS": codecName = "DTS"
        case "DTS-HD", "DTSHD": codecName = "DTS-HD MA"
        case "TRUEHD", "MLP": codecName = "Dolby TrueHD"
        case "FLAC": codecName = "FLAC"
        default: codecName = codec
        }

        let channelDesc: String
        switch channels {
        case 8: channelDesc = "7.1"
        case 6: channelDesc = "5.1"
        case 2: channelDesc = String(localized: "Stereo")
        case 1: channelDesc = String(localized: "Mono")
        default: channelDesc = channels > 0 ? "\(channels)ch" : ""
        }

        if channelDesc.isEmpty {
            return codecName
        }
        return "\(codecName) \(channelDesc)"
    }

    /// The hls route's only use of chapter images is AVPlayer's navigation markers, so they load
    /// here, just before `loadAVPlayer`, and never on the Aether start path.
    private func loadChapterThumbnailsForHLS() async {
        chapterThumbnails = [:]
        guard let chapters = metadata.Chapter, !chapters.isEmpty else { return }
        let generation = itemGeneration
        await fetchChapterThumbnails(chapters: chapters)
        if generation != itemGeneration { chapterThumbnails = [:] }
    }

    /// Fetch chapter thumbnail images, three at a time, through the shared image cache.
    private func fetchChapterThumbnails(chapters: [TitleChapter]) async {
        let thumbChapters: [(index: Int, url: URL)] = chapters.compactMap { chapter in
            guard let index = chapter.index, let url = chapterThumbnailURL(chapter) else { return nil }
            return (index, url)
        }
        guard !thumbChapters.isEmpty else { return }

        let results = await BoundedFanOut.map(thumbChapters, width: 3) { chapter in
            (chapter.index, await ImageCacheManager.shared.imageData(for: chapter.url))
        }
        for (index, data) in results {
            if let data { chapterThumbnails[index] = data }
        }
    }

    /// A chapter's image from the title's detail (the shim numbers chapters from 1 in detail order).
    func chapterThumbnailURL(_ chapter: TitleChapter) -> URL? {
        artworkURL { playback in
            guard let index = chapter.index, playback.detail.chapters.indices.contains(index - 1) else { return nil }
            return playback.detail.chapters[index - 1].thumbnailURL
        }
    }

    /// A still for a chapter the server has no thumb for: the server's trickplay, else an engine decode.
    func chapterStill(at time: TimeInterval) async -> UIImage? {
        if case .provider(let playback) = source,
           let still = await providerScrubPreviews.image(at: time, for: playback) {
            return UIImage(cgImage: still)
        }
        guard let frame = await aetherPlayer?.scrubFrame(atSeconds: time, maxWidth: 640) else { return nil }
        return UIImage(cgImage: frame)
    }

    /// Build navigation markers from the item's chapters (preferred) or intro/credits markers (fallback).
    private func buildNavigationMarkers() -> [AVNavigationMarkersGroup]? {
        // Prefer real chapters from the media file (the metadata carries these, not the Part)
        let chapters = metadata.Chapter ?? []
        if !chapters.isEmpty {
            let timedGroups: [AVTimedMetadataGroup] = chapters.compactMap { chapter in
                guard let startMs = chapter.startTimeOffset,
                      let endMs = chapter.endTimeOffset else { return nil }

                let start = CMTime(value: CMTimeValue(startMs), timescale: 1000)
                let end = CMTime(value: CMTimeValue(endMs), timescale: 1000)
                let range = CMTimeRange(start: start, end: end)

                let title = chapter.tag ?? String(localized: "Chapter \(chapter.index ?? 0)")
                var items = [makeMetadataItem(.commonIdentifierTitle, value: title)]

                if let index = chapter.index, let imageData = chapterThumbnails[index] {
                    items.append(makeMetadataItem(.commonIdentifierArtwork, value: imageData))
                }

                return AVTimedMetadataGroup(items: items, timeRange: range)
            }
            if !timedGroups.isEmpty {
                return [AVNavigationMarkersGroup(title: nil, timedNavigationMarkers: timedGroups)]
            }
        }

        // Fall back to the server's markers (intro, credits)
        guard let markers = metadata.Marker, !markers.isEmpty else { return nil }

        let timedGroups: [AVTimedMetadataGroup] = markers.compactMap { marker in
            guard let startMs = marker.startTimeOffset,
                  let endMs = marker.endTimeOffset else { return nil }

            let start = CMTime(value: CMTimeValue(startMs), timescale: 1000)
            let end = CMTime(value: CMTimeValue(endMs), timescale: 1000)
            let range = CMTimeRange(start: start, end: end)

            let titleItem = makeMetadataItem(.commonIdentifierTitle, value: marker.type?.capitalized ?? String(localized: "Marker"))
            return AVTimedMetadataGroup(items: [titleItem], timeRange: range)
        }

        guard !timedGroups.isEmpty else { return nil }
        return [AVNavigationMarkersGroup(title: nil, timedNavigationMarkers: timedGroups)]
    }

    /// Helper to create an AVMutableMetadataItem.
    private func makeMetadataItem(_ identifier: AVMetadataIdentifier, value: Any) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as? NSCopying & NSObjectProtocol
        item.extendedLanguageTag = "und"
        return item.copy() as! AVMetadataItem
    }

    /// Remedia: what a failure the engine reported becomes (`RemediaPlaybackRescue`). True when it
    /// is not shown, because another try takes the title's place, its sound made again or the
    /// server's conversion: at once, or when the `load` that is still running returns and
    /// `loadRemakingSound` throws the failure.
    private func rescues(_ failure: PlayerError, reportedBy player: AetherPlayer) -> Bool {
        let remake = aetherPlayer === player && playbackPlan != nil
            && RemediaPlaybackRescue.remakesSound(after: failure, alreadyRemade: remakesSound)
        let canFallBack = aetherPlayer === player && planHasHLSFallback(playbackPlan)
            && !hasAttemptedRemediaHLSFallback
        let answer = rescue.engineFailed(failure, canFallBack: remake || canFallBack)
        guard case .fallBack(let time) = answer else { return answer == .hold }
        let kind = classifyDirectPlayFailure(failure)
        diagnostics.recordPrimaryFailure(failure, kind: kind, route: "aether", engineKind: failure.engineKind)
        cancelAetherStallWatchdog()
        updatePlaybackState(.loading)
        // In line with the quality and track reloads, and dropped with them when the item changes.
        enqueueStreamWork { vm in
            do {
                if remake, let plan = vm.playbackPlan {
                    // The sound made again comes before the server: the same start, loaded that way.
                    vm.noteSoundRemade(after: failure)
                    try await vm.startWithFallback(plan: plan, startTime: time)
                    vm.activePlayer_play()
                } else {
                    try await vm.attemptRemediaHLSFallback(resumeTime: time, reason: "aether_failed_before_first_frame",
                                                           failureKind: kind)
                    vm.player?.play()
                }
            } catch {
                if isCancellationError(error) || Task.isCancelled { return }
                vm.errorMessage = ((error as? PlayerError) ?? .loadFailed(error.localizedDescription)).userFacingDescription
                vm.updatePlaybackState(.failed(.loadFailed(error.localizedDescription)))
            }
        }
        return true
    }

    /// One-shot fallback to the server's conversion.
    private func attemptRemediaHLSFallback(
        resumeTime: TimeInterval,
        reason: String,
        failureKind: DirectPlayFailureKind
    ) async throws {
        guard !isAttemptingRemediaHLSFallback else {
            throw PlayerError.loadFailed("HLS fallback already in progress")
        }
        guard !hasAttemptedRemediaHLSFallback else {
            throw PlayerError.loadFailed("Already attempted HLS fallback")
        }

        isAttemptingRemediaHLSFallback = true
        hasAttemptedRemediaHLSFallback = true
        defer { isAttemptingRemediaHLSFallback = false }

        DiagLog.error(.playback, "Fallback to HLS: \(failureKind.rawValue), \(reason.prefix(200))")

        guard let fallback = try await switchToProviderTranscode(resumeTime: resumeTime) else {
            throw PlayerError.loadFailed("Unable to build HLS fallback URL")
        }

        // The Aether session is torn down here, so this is the point the
        // session stops being the planned route. Tagged before the preflight:
        // a fallback that dies in preflight still died on HLS.
        transcodeTrackIDs = nil
        beginHLSSwitch(to: fallback)

        diagnostics.step("hls_fallback_preflight", detail: "reason=\(reason) kind=\(failureKind.rawValue)")
        let transcodeReady = await waitForHLSTranscodeReady(url: fallback.url, headers: fallback.headers)
        if !transcodeReady {
            // Capture with the full causal chain: the Aether failure
            // that sent us here, plus what the server said on all 8 preflight
            // polls. Reported as `fallback_preflight_failed` — the user got
            // NOTHING, both routes died.
            let error = PlayerError.loadFailed("HLS transcode session failed to start")
            diagnostics.step("hls_fallback_preflight_failed")
            diagnostics.capture(error, event: "fallback_preflight_failed", extraTags: [
                "fallback_reason": reason,
                "player_type": "avplayer"
            ])
            throw error
        }
        diagnostics.step("hls_fallback_preflight_ready")

        try await finishHLSSwitch(to: fallback, resumeTime: resumeTime)
    }

    /// First half of moving onto an HLS URL: stops any Aether session and points the
    /// session at the new URL. The caller preflights.
    private func beginHLSSwitch(to hls: (url: URL, headers: [String: String])) {
        cancelAetherStallWatchdog()
        // Left running, Aether keeps its audio under the AVPlayer and holds the
        // render surface (UniversalPlayerView switches surfaces on aetherPlayer == nil).
        releaseAetherPlayer()
        teardownAVPlayerObservers()
        player?.pause()
        streamURL = hls.url
        streamHeaders = hls.headers
        activeRoute = .hls(url: hls.url, headers: hls.headers)
        AppHangContext.setPlaybackRoute(activeRoute?.description)
        stallTracker.noteSeekOrLoad(at: Date())
    }

    /// Second half: load the preflighted URL and seek to where playback was.
    private func finishHLSSwitch(to hls: (url: URL, headers: [String: String]),
                                 resumeTime: TimeInterval) async throws {
        await loadChapterThumbnailsForHLS()
        try loadAVPlayer(url: hls.url, headers: hls.headers)
        if resumeTime > 0 {
            await player?.seek(to: CMTime(seconds: resumeTime, preferredTimescale: 600))
        }
        stallTracker.noteSeekOrLoad(at: Date())
    }

    /// Callers move to HLS, whose track ids are the server's stream ids, so the engine-indexed lists go too.
    private func releaseAetherPlayer() {
        guard let ap = aetherPlayer else { return }
        ap.stop()
        aetherPlayer = nil
        aetherSubtitleModel.update(cues: [])
        assTrack = nil
        audioTracks = []
        subtitleTracks = []
    }

    private func releaseAVPlayer() {
        guard player != nil else { return }
        teardownAVPlayerObservers()
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        _playerForCleanup = nil
    }

    /// The provider's server transcode, from where playback stopped. A new
    /// play session: the old one is stopped, and the stored stream and its
    /// reporter follow the new one. Returns the URL to play with the headers its
    /// server wants.
    /// `maxBitrate` (bps) caps it; nil leaves the bitrate to the server.
    func switchToProviderTranscode(resumeTime: TimeInterval, maxBitrate: Int? = nil,
                                   tracks: TrackPicks = TrackPicks()) async throws -> (url: URL, headers: [String: String])? {
        guard case .provider(var playback) = source else { return nil }
        playback.stream = try await playback.provider.transcodeStream(
            for: playback.item.ref,
            sourceID: providerTargetSourceID ?? playback.stream.source.id,
            startTime: resumeTime,
            maxBitrate: maxBitrate,
            // A shim stream id is the provider's index.
            audioStreamIndex: tracks.audio,
            subtitleStreamIndex: tracks.subtitle?.providerStreamIndex
        )
        try Task.checkCancellation()
        providerTargetSourceID = nil
        playback.quality.choice = qualityChoice
        playback.quality.plan = activeStreamPlan
        await stopProviderReporter(at: resumeTime)
        setProviderStream(playback)
        return playback.stream.source.streamURL.map { ($0, playback.stream.headers) }
    }

    /// The playing version's uncapped stream as a new play session, or nil when the
    /// server would only transcode it (nothing changes then).
    private func resolveProviderOriginal(at time: TimeInterval) async throws -> PlaybackPlan? {
        guard case .provider(var playback) = source else { return nil }
        let stream = try await playback.provider.resolveStream(for: playback.item.ref,
                                                               sourceID: providerTargetSourceID ?? playback.stream.source.id)
        try Task.checkCancellation()
        guard stream.source.streamKind != .hlsTranscode, let plan = Self.providerPlan(for: stream) else { return nil }
        providerTargetSourceID = nil
        playback.stream = stream
        playback.quality.choice = qualityChoice
        playback.quality.plan = .original
        await stopProviderReporter(at: time)
        setProviderStream(playback)
        return plan
    }

    // MARK: - Streaming Quality

    /// The in-player Quality menu. Holds for the rest of this player session, Up Next included.
    func selectQuality(_ quality: StreamingQuality) {
        sessionQuality = quality
        enqueueStreamWork { vm in
            let before = vm.planSnapshot
            let tracks = vm.currentServerTrackIDs()
            let picks = vm.currentTrackPicks
            await vm.decideStreamPlan()
            let sameVersion = vm.versionID == before.version
            guard vm.activeStreamPlan != before.plan || !sameVersion else { return }
            // Another version's stream ids mean nothing on this one, so the picks carry over by language.
            await vm.reloadStream(toOriginal: vm.activeStreamPlan == .original, reason: "quality_menu",
                                  tracks: sameVersion ? tracks : vm.serverTrackIDs(carrying: picks), restoring: before)
        }
    }

    /// Picks this item's version and plan. Probes only when Auto has no fresh measurement.
    private func decideStreamPlan() async {
        guard case .provider(let playback) = source else { return }
        await decideProviderPlan(probing: playback.quality.probeURL)
    }

    /// A new plan, re-picking the version under the cap.
    private func decideProviderPlan(probing url: URL?) async {
        guard case .provider(let playback) = source else { return }
        let setting = sessionQuality ?? StreamingQuality.setting(home: isHomeLocation)
        qualityChoice = setting
        stallTracker = StallTracker()
        var measured: Int?
        if QualityDecision.needsProbe(setting: setting) {
            let throughput = await ProviderPlayback.measure(url, reusing: lastThroughput)
            if let throughput { lastThroughput = throughput }
            measured = throughput?.kbps
        }
        let cap = QualityDecision.capKbps(setting: setting, measuredKbps: measured)
        let playing = playback.stream.source
        var target = VersionRanking.choose(baseVersionChoice, from: playback.detail.mediaSources, capKbps: cap) ?? playing
        if target.id == playing.id { target = playing }
        if target.id != versionID {
            metadata = ProviderPlaybackMetadata.make(detail: playback.detail, source: target, extras: playback.extras)
        }
        providerTargetSourceID = target.id == playing.id ? nil : target.id
        // The detail's entry is the file itself, never a transcode's numbers.
        let file = playback.detail.mediaSources.first { $0.id == target.id } ?? target
        activeStreamPlan = QualityDecision.decide(setting: setting, sourceKbps: file.sourceKbps,
                                                  measuredKbps: measured)
        diagnostics.step("quality_decided", detail: "setting=\(setting.rawValue) plan=\(activeStreamPlan.step?.kbps ?? 0)")
    }

    /// Auto's step-down: two stalls within a minute, or one lasting 10 s. Seeks and loads never count.
    private func trackQualityStall(from previous: UniversalPlaybackState, to next: UniversalPlaybackState) {
        guard next == .buffering else {
            if previous == .buffering {
                longStallTask?.cancel()
                longStallTask = nil
            }
            return
        }
        guard previous != .buffering, qualityChoice == .auto, !isReloadingStream, !isSwappingItem else { return }
        switch stallTracker.bufferingStarted(at: Date()) {
        case .ignored:
            break
        case .stepDown:
            stepDownQuality(reason: "repeated_stalls")
        case .counted:
            longStallTask?.cancel()
            longStallTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(StallTracker.longStall))
                guard let self, !Task.isCancelled, self.playbackState == .buffering else { return }
                self.stepDownQuality(reason: "long_stall")
            }
        }
    }

    /// One ladder step below what plays, reloaded at the playhead. Never steps up.
    private func stepDownQuality(reason: String) {
        longStallTask?.cancel()
        longStallTask = nil
        stallTracker.noteStepDown()
        // The watchdog's seek-and-kick would race the reload.
        cancelAetherStallWatchdog()
        enqueueStreamWork { vm in
            guard let step = QualityDecision.stepDown(from: vm.activeStreamPlan,
                                                      sourceKbps: vm.metadata.Media?.first?.sourceKbps) else { return }
            let before = vm.planSnapshot
            vm.activeStreamPlan = .transcode(step)
            let crumb = Breadcrumb(level: .info, category: "playback.quality")
            crumb.message = "Auto stepped down (\(reason))"
            crumb.data = ["step_kbps": step.kbps]
            SentryBridge.addBreadcrumb(crumb)
            await vm.reloadStream(toOriginal: false, reason: "quality_step_down", tracks: vm.currentServerTrackIDs(),
                                  restoring: before)
        }
    }

    /// A transcode carries the server's selected audio and subtitle, so a new pick restarts it at the playhead.
    private func reloadTranscodeForTrackChange() {
        guard case .hls = activeRoute, player != nil, !trackReloadQueued else { return }
        trackReloadQueued = true
        enqueueStreamWork { vm in
            vm.trackReloadQueued = false
            guard vm.aetherPlayer == nil, case .hls = vm.activeRoute else { return }
            await vm.reloadStream(toOriginal: false, reason: "track_change", tracks: vm.currentServerTrackIDs(),
                                  restoring: vm.planSnapshot)
        }
    }

    /// Cancelling the newest task cancels the whole chain. Work queued for an item that was swapped out never runs.
    private func enqueueStreamWork(_ work: @escaping @MainActor (UniversalPlayerViewModel) async -> Void) {
        let previous = streamWorkTask
        let stops = stopCount
        let generation = itemGeneration
        streamWorkTask = Task { @MainActor [weak self] in
            await withTaskCancellationHandler {
                await previous?.value
            } onCancel: {
                previous?.cancel()
            }
            guard let self, stops == self.stopCount, generation == self.itemGeneration,
                  !Task.isCancelled else { return }
            self.isReloadingStream = true
            defer { self.isReloadingStream = false }
            await work(self)
        }
    }

    /// Reloads at the playhead on the file or on a transcode at `activeStreamPlan`'s step,
    /// keeping the paused state and the audio and subtitle picks.
    /// A provider that will not transcode leaves the old stream playing and the plan as `snapshot` had it.
    private func reloadStream(toOriginal: Bool, reason: String, tracks: TrackPicks,
                              restoring snapshot: PlanSnapshot) async {
        let resumeTime = playheadForReload
        let resume = playbackState != .paused
        diagnostics.step("quality_reload", detail: "reason=\(reason) step=\(activeStreamPlan.step?.kbps ?? 0)")
        do {
            if toOriginal {
                try await reloadOriginal(at: resumeTime, tracks: tracks)
            } else {
                try await reloadTranscode(at: resumeTime, tracks: tracks)
            }
            guard !Task.isCancelled else { return }
            if resume {
                activePlayer_play()
            } else {
                activePlayer_pause()
                updatePlaybackState(.paused)
            }
        } catch MediaProviderError.transcodeRequired {
            activeStreamPlan = snapshot.plan
            metadata = snapshot.metadata
            providerTargetSourceID = snapshot.providerTargetSourceID
            diagnostics.step("quality_reload_unsupported", detail: "reason=\(reason)")
        } catch {
            if isCancellationError(error) || Task.isCancelled { return }
            errorMessage = (error as? PlayerError)?.userFacingDescription
                ?? PlayerError.loadFailed(error.localizedDescription).userFacingDescription
            updatePlaybackState(.failed(.loadFailed(error.localizedDescription)))
            diagnostics.capture(error, event: "quality_reload_failed", extraTags: [
                "quality_reload_reason": reason,
                "player_type": toOriginal ? "aether" : "avplayer"
            ])
        }
    }

    /// The AVPlayer item's own clock; the periodic observer behind `currentTime` lags a fresh seek.
    private var playheadForReload: TimeInterval {
        if aetherPlayer == nil, let seconds = player?.currentTime().seconds, seconds.isFinite, seconds > 0 {
            return seconds
        }
        return currentTime
    }

    private func reloadTranscode(at time: TimeInterval, tracks: TrackPicks) async throws {
        guard let hls = try await switchToProviderTranscode(
            resumeTime: time, maxBitrate: activeStreamPlan.step.map { $0.kbps * 1000 }, tracks: tracks) else {
            throw PlayerError.loadFailed("Unable to start the provider transcode")
        }
        transcodeTrackIDs = tracks
        try Task.checkCancellation()
        beginHLSSwitch(to: hls)
        guard await waitForHLSTranscodeReady(url: hls.url, headers: hls.headers) else {
            throw PlayerError.loadFailed("HLS transcode session failed to start")
        }
        try Task.checkCancellation()
        try await finishHLSSwitch(to: hls, resumeTime: time)
        playbackPlan = PlaybackPlan(policy: .directPlayFirst, primary: .hls(url: hls.url, headers: hls.headers),
                                    fallbacks: [], reasoning: ["quality_reload"])
        // Reseeds in the server's stream ids from `transcodeTrackIDs`.
        audioTracks = []
        subtitleTracks = []
        updateTrackLists()
    }

    /// Back to the untouched file at `time`, through the same start a fresh play uses.
    private func reloadOriginal(at time: TimeInterval, tracks: TrackPicks) async throws {
        let plan = try await resolveProviderOriginal(at: time)
        try Task.checkCancellation()
        guard let plan, case .aether(let url, let headers) = plan.primary else {
            // A server that won't direct play this file serves its uncapped transcode instead.
            return try await reloadTranscode(at: time, tracks: tracks)
        }
        releaseAVPlayer()
        playbackPlan = plan
        activeRoute = plan.primary
        AppHangContext.setPlaybackRoute(plan.primary.description)
        streamURL = url
        streamHeaders = headers ?? [:]
        hasAttemptedRemediaHLSFallback = false
        // Engine ids differ from the server's ids, so the picks re-apply once the engine lists its tracks.
        initialAudioTrackId = tracks.audio
        switch tracks.subtitle {
        case .off: initialSubtitleSelection = .off
        case .track(let id): initialSubtitleSelection = .track(id: id)
        case nil: initialSubtitleSelection = .auto
        }
        hasAppliedAudioPreference = false
        hasAppliedSubtitlePreference = false
        subtitlesPickedOff = false
        audioTracks = []
        subtitleTracks = []
        aetherPlayer?.prepareForItemReplacement()
        try await startWithFallback(plan: plan, startTime: time)
    }

    /// The playing picks as server stream ids, which survive a route change.
    private func currentServerTrackIDs() -> TrackPicks {
        guard aetherPlayer != nil else {
            return TrackPicks(audio: currentAudioTrackId, subtitle: SubtitlePick(currentSubtitleTrackId))
        }
        let audio = currentAudioTrackId.flatMap {
            TrackMerge.serverID(forEngine: $0, engine: audioTracks, server: serverAudioTracksFromMetadata())
        }
        guard let subtitleId = currentSubtitleTrackId, subtitleId != Self.generatedSubtitleId else {
            return TrackPicks(audio: audio, subtitle: .off)
        }
        // A track the server can't name leaves its choice alone.
        let subtitle = TrackMerge.serverID(forEngine: subtitleId, engine: subtitleTracks,
                                           server: serverSubtitleTracksFromMetadata())
        return TrackPicks(audio: audio, subtitle: subtitle.map(SubtitlePick.track))
    }

    /// The playing audio and subtitle tracks; a nil subtitle is off.
    private var currentTrackPicks: (audio: MediaTrack?, subtitle: MediaTrack?) {
        (audioTracks.first { $0.id == currentAudioTrackId },
         currentSubtitleTrackId.flatMap { id in subtitleTracks.first { $0.id == id } })
    }

    /// `picks` matched by language and kind onto the version `metadata` now carries.
    private func serverTrackIDs(carrying picks: (audio: MediaTrack?, subtitle: MediaTrack?)) -> TrackPicks {
        let audio = picks.audio.flatMap {
            TrackIntentResolver.resolveAudio(intent: AudioIntent(from: $0), in: serverAudioTracksFromMetadata())?.id
        }
        let subtitle = picks.subtitle.flatMap {
            TrackIntentResolver.resolveSubtitle(intent: SubtitleIntent(from: $0), in: serverSubtitleTracksFromMetadata())?.id
        }
        return TrackPicks(audio: audio, subtitle: SubtitlePick(subtitle))
    }

    /// What a quality reload restores when a provider will not serve the new plan.
    struct PlanSnapshot {
        let plan: StreamPlan
        let metadata: TitleMetadata
        let providerTargetSourceID: String?
        let version: String?
    }

    private var planSnapshot: PlanSnapshot {
        PlanSnapshot(plan: activeStreamPlan, metadata: metadata,
                     providerTargetSourceID: providerTargetSourceID, version: versionID)
    }

    /// The version the next reload plays: the provider's source id.
    private var versionID: String? {
        switch source {
        case .provider(let playback): providerTargetSourceID ?? playback.stream.source.id
        }
    }

    // MARK: - Failure Probe

    /// After an aether startup failure, fetch the first bytes of the stream and record
    /// what the server returned (AVERROR_INVALIDDATA: the body is not media).
    /// Diagnostic only: runs from the aether failure catch, never awaited, swallows every
    /// error. Do not move it onto the success path. `url` is never logged.
    private func probeStreamBodyForDiagnostics(
        url: URL,
        headers: [String: String],
        error: Error,
        kind: DirectPlayFailureKind
    ) {
        // A deadline expiry is a hang, not a bad body: nothing to probe.
        if error is AetherLoadTimeoutPolicy.TimedOut { return }

        Task { @MainActor [weak self] in
            guard let self else { return }

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            // Short: a probe that outlives the session is useless.
            request.timeoutInterval = 5
            request.setValue(StreamBodyClassifier.probeRangeHeader, forHTTPHeaderField: "Range")
            for (key, value) in headers {
                request.addValue(value, forHTTPHeaderField: key)
            }

            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse else {
                return
            }

            let classification = StreamBodyClassifier.classify(data)
            let summary = StreamBodyClassifier.describe(
                status: http.statusCode,
                contentType: http.value(forHTTPHeaderField: "Content-Type"),
                classification: classification,
                byteCount: data.count
            )

            self.diagnostics.recordFailureBodyProbe(
                summary: summary,
                classification: classification.rawValue,
                status: http.statusCode,
                error: error,
                kind: kind
            )
        }
    }

    // MARK: - HLS Transcode Preflight

    /// Wait until the transcode's manifest and at least one segment are served.
    /// Returns false if the transcode failed to start.
    private func waitForHLSTranscodeReady(url: URL, headers: [String: String]) async -> Bool {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10

        // Add auth headers
        for (key, value) in headers {
            request.addValue(value, forHTTPHeaderField: key)
        }

        // Try up to 8 times with delays to give the server time to start the transcode
        for attempt in 1...8 {
            do {

                // Remedia: read as a playlist, which stops at a body that is none (`RemediaPlaylistRead`).
                let (data, response) = try await RemediaPlaylistRead.data(for: request)

                if let httpResponse = response as? HTTPURLResponse {

                    if httpResponse.statusCode == 200 && data.count > 0 {
                        if let content = String(data: data, encoding: .utf8) {
                            // Check for valid HLS manifest with actual content
                            let hasHeader = content.contains("#EXTM3U")
                            let hasVariants = content.contains(".m3u8")
                            let hasSegments = content.contains("#EXTINF")

                            if hasHeader && hasVariants {
                                // This is a master playlist - follow a variant to check for segments
                                if let variantReady = await checkVariantPlaylist(masterContent: content, baseURL: url, headers: headers), variantReady {
                                    diagnostics.recordPreflightAttempt(attempt, outcome: "ready (variant has segments)")
                                    return true
                                } else {
                                    // Master resolved but the variant has no #EXTINF yet:
                                    // the transcoder started but is not producing segments.
                                    // Distinct from a 404.
                                    diagnostics.recordPreflightAttempt(attempt, outcome: "200 master, variant has NO segments (transcoder starving)")
                                }
                            } else if hasHeader && hasSegments {
                                // This is already a media playlist with segments
                                diagnostics.recordPreflightAttempt(attempt, outcome: "ready (media playlist has segments)")
                                return true
                            } else if hasHeader {
                                // Has header but no content yet
                                diagnostics.recordPreflightAttempt(attempt, outcome: "200 manifest header only, no variants/segments")
                            } else {
                                print("🎬 [HLSPreflight] Invalid manifest content")
                                // A 200 that is not a manifest is usually the server's HTML
                                // error page. Record a prefix so we can tell.
                                let prefix = content.prefix(120).replacingOccurrences(of: "\n", with: " ")
                                diagnostics.recordPreflightAttempt(attempt, outcome: "200 but NOT a manifest: \(prefix)")
                            }
                        } else {
                            diagnostics.recordPreflightAttempt(attempt, outcome: "200 but body is not UTF-8 (\(data.count) bytes)")
                        }
                    } else if httpResponse.statusCode == 404 || httpResponse.statusCode == 503 {
                        // Transcode not started yet
                        diagnostics.recordPreflightAttempt(attempt, outcome: "HTTP \(httpResponse.statusCode) (transcode not started)")
                    } else {
                        print("🎬 [HLSPreflight] Unexpected status \(httpResponse.statusCode)")
                        diagnostics.recordPreflightAttempt(attempt, outcome: "HTTP \(httpResponse.statusCode) (unexpected)")
                    }
                }
            } catch let refusal as RemediaPlaylistRead.NotAPlaylist {
                // Remedia: a file will not turn into a playlist, and each asking starts the server's work again.
                diagnostics.recordPreflightAttempt(attempt, outcome: "not a playlist: \(refusal.type ?? "no type")")
                return false
            } catch {
                print("🎬 [HLSPreflight] Error: \(error.localizedDescription)")
                let nsError = error as NSError
                diagnostics.recordPreflightAttempt(
                    attempt,
                    outcome: "transport error \(nsError.domain) code=\(nsError.code): \(error.localizedDescription)"
                )
            }

            // Wait before retrying (increasing delay: 0.5s, 1s, 1.5s, 2s, 2.5s, 3s, 3.5s, 4s)
            if attempt < 8 {
                let delay = Double(attempt) * 0.5
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }

        DiagLog.error(.playback, "HLS transcode failed to start after 8 attempts")
        return false
    }

    /// The first variant playlist a master names, resolved against `baseURL`.
    /// Matched on the path: a variant line can carry a query
    /// ("main.m3u8?ApiKey=...").
    static func firstVariantURL(inMaster masterContent: String, baseURL: URL) -> URL? {
        for line in masterContent.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // An empty line would resolve to the master itself.
            if !trimmed.isEmpty, !trimmed.hasPrefix("#"),
               let url = URL(string: trimmed, relativeTo: baseURL),
               url.path.hasSuffix(".m3u8") {
                return url.absoluteURL
            }
        }
        return nil
    }

    /// Check if a variant playlist has actual segments ready
    private func checkVariantPlaylist(masterContent: String, baseURL: URL, headers: [String: String]) async -> Bool? {
        guard let variant = Self.firstVariantURL(inMaster: masterContent, baseURL: baseURL) else {
            print("🎬 [HLSPreflight] No variant playlist URL found in master")
            return nil
        }

        var request = URLRequest(url: variant)
        request.httpMethod = "GET"
        request.timeoutInterval = 5

        for (key, value) in headers {
            request.addValue(value, forHTTPHeaderField: key)
        }

        do {
            let (data, response) = try await RemediaPlaylistRead.data(for: request)  // Remedia: as above

            if let httpResponse = response as? HTTPURLResponse,
               httpResponse.statusCode == 200,
               let content = String(data: data, encoding: .utf8) {

                // Check if variant playlist has actual segments
                let hasSegments = content.contains("#EXTINF")
                let hasMediaContent = content.contains(".mp4") || content.contains(".ts") || content.contains(".m4s")

                if hasSegments && hasMediaContent {
                    return true
                } else {
                    return false
                }
            } else {
                return false
            }
        } catch {
            print("🎬 [HLSPreflight] Failed to fetch variant: \(error.localizedDescription)")
            return false
        }
    }

    func stopPlayback() {
        stopCount += 1
        if case .failed = playbackState {
            diagnostics.noteEnd(.failed, position: currentTime)
        } else {
            diagnostics.noteEnd(.userExit, position: currentTime)
        }
        streamPreparationTask?.cancel()
        streamPreparationTask = nil
        streamWorkTask?.cancel()
        longStallTask?.cancel()
        longStallTask = nil
        cancelAetherStallWatchdog()
        titleLogoResolveTask?.cancel()
        titleLogoResolveTask = nil
        clearReplayWindow()
        contentFilter.reset()
        muteEdgeWork?.cancel()
        muteEdgeWork = nil
        subtitleImageReader.read([])
        releaseThumbnailCache()
        cancelEngineThumbnail()

        // Clear the active playback route and content from the App Hang scope
        // so a later hang off the player isn't tagged with a stale
        // route or content shape.
        AppHangContext.setPlaybackRoute(nil)
        AppHangContext.clearContent()
        bufferingStartedAt = nil

        // Stop AetherPlayer if active
        aetherPlayer?.stop()
        aetherPlayer = nil
        aetherSubtitleModel.update(cues: [])
        assTrack = nil

        teardownAVPlayerObservers()
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        _playerForCleanup = nil

        controlsTimer?.invalidate()
        wheelScrubbingTimer?.invalidate()
        wheelScrubbingTimer = nil
        wheelScrubbing = false
        // The pause screen comes down through its one path (`pausePresentation`
        // back to `.frame`), so the container restores the picture and stops the
        // screen's timers however the player is left.
        cancelPausedPosterTimer()
        hideCompatibilityNotice()

        // Reset display criteria to default (allows TV to return to normal mode)
        DisplayCriteriaManager.shared.reset()

        // Re-enable screensaver
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func togglePlayPause() {
        hidePausedPoster()
        if isPlaying {
            activePlayer_pause()
        } else {
            activePlayer_play()
        }
        showControlsTemporarily()
    }

    /// Resume playback (used by remote commands)
    func resume() {
        pausedDueToAppInactive = false
        hidePausedPoster()
        activePlayer_play()
        showControlsTemporarily()
    }

    /// Pause playback (used by remote commands)
    func pause() {
        activePlayer_pause()
        showControlsTemporarily()
    }

    // MARK: - Active Player Helpers

    private func activePlayer_play() {
        if let ap = aetherPlayer {
            ap.play()
            return
        }
        player?.play()
    }

    private func activePlayer_pause() {
        if let ap = aetherPlayer {
            ap.pause()
            return
        }
        player?.pause()
    }

    private func handleAetherBufferingChanged(_ buffering: Bool, player: AetherPlayer) {
        guard aetherPlayer === player else { return }

        if buffering {
            updatePlaybackState(.buffering)
            startAetherStallWatchdog(for: player)
        } else {
            cancelAetherStallWatchdog()
            if playbackState == .buffering {
                updatePlaybackState(player.isPlaying ? .playing : .paused)
            }
        }
    }

    private func cancelAetherStallWatchdog() {
        aetherStallWatchdogTask?.cancel()
        aetherStallWatchdogTask = nil
    }

    private func startAetherStallWatchdog(for player: AetherPlayer) {
        cancelAetherStallWatchdog()

        // A paused session isn't stalled, it's parked, so there is nothing to
        // recover and a recovery kick would be a restart the user never asked
        // for.
        guard StallWatchdogPolicy.shouldArm(
            userIntendsToPlay: player.intendsToPlay,
            playbackState: playbackState
        ) else { return }

        let baselineTime = currentTime
        aetherStallWatchdogTask = Task { @MainActor [weak self, weak player] in
            guard let self, let player else { return }

            try? await Task.sleep(nanoseconds: UInt64(self.aetherStallRecoveryDelay * 1_000_000_000))
            guard !Task.isCancelled,
                  self.aetherPlayer === player,
                  player.isBuffering else { return }

            // Re-checked here, not just at arm time: the delay is 20s, and the
            // user can pause or the screensaver can take the display in that
            // window. `play()` below may rebuild the whole Aether session (it
            // runs any pending foreground reload), so this is the guard that
            // keeps a dimmed, paused Apple TV from bursting back into playback.
            guard StallWatchdogPolicy.shouldKick(
                userIntendsToPlay: player.intendsToPlay,
                playbackState: self.playbackState,
                applicationState: UIApplication.shared.applicationState
            ) else { return }

            let recoveryTime = self.currentTime
            guard recoveryTime <= baselineTime + 0.5 else { return }

            let kickTarget = min(max(0, recoveryTime + 0.1), max(player.duration, recoveryTime))
            await player.seek(to: kickTarget)
            player.play()

            try? await Task.sleep(nanoseconds: UInt64(self.aetherStallFailureDelay * 1_000_000_000))
            guard !Task.isCancelled,
                  self.aetherPlayer === player,
                  player.isBuffering,
                  self.currentTime <= recoveryTime + 0.5 else { return }

            let error = PlayerError.networkError("Aether playback stalled while waiting for buffered media")
            self.errorMessage = error.userFacingDescription
            self.updatePlaybackState(.failed(error))
        }
    }

    /// - Parameter revealsControls: whether the seek should surface the
    ///   transport chrome (the normal reveal-the-scrubber affordance). A marker
    ///   skip taken while the chrome is hidden passes `false` so the jump
    ///   doesn't pop the rail open.
    func seek(to time: TimeInterval, revealsControls: Bool = true, exact: Bool = false) async {
        // An absolute seek (scrub commit, marker skip) supersedes any relative
        // one still in flight; the next skip starts from where this lands.
        seekGeneration += 1
        inFlightRelativeSeekTarget = nil
        stallTracker.noteSeekOrLoad(at: Date())
        diagnostics.noteSeek()
        if let ap = aetherPlayer {
            await ap.seek(to: time, exact: exact)
        } else {
            await player?.seek(to: CMTime(seconds: time, preferredTimescale: 600))
        }
        stallTracker.noteSeekOrLoad(at: Date())
        if revealsControls { showControlsTemporarily() }
    }

    func seekRelative(by seconds: TimeInterval) async {
        hidePausedPoster()
        // The skip glyph shows on the press, not after the seek lands.
        let intSeconds = Int(abs(seconds))
        showSeekIndicator(seconds >= 0 ? .forward(intSeconds) : .backward(intSeconds))
        let base = inFlightRelativeSeekTarget ?? currentTime
        let targetTime = max(0, min(base + seconds, duration))
        // Remedia: with Up Next dismissed, a skip onto the title's end (within a second, the measure Skip Credits
        // uses) is not made. The title is finished, as Skip Credits does, and Up Next comes back. By its source the
        // engine reports a title paused once a seek's target is within half a second of its end, and by its comments
        // no end of playback follows a seek to the very end: the button stood on the last frame. Only a skip and a
        // scrub are judged, here and in `commitScrub`: every other seek is left to the engine (the content filter's
        // lands short of the end on purpose).
        if upNextCollapsed, MarkerSkipPolicy.outcome(isCredits: true, markerEnd: targetTime, duration: duration) == .finish { return await finishPlayback() }
        // tvOS Show on Skip Back covers skips back of up to 30s in total.
        if seconds < 0, (replayWindow?.invokedAt ?? base) - targetTime <= 30,
           Self.systemShowsSubtitlesOnSkipBack() {
            openCaptionWindow(until: base)
        } else if seconds > 0, let window = replayWindow, targetTime >= window.invokedAt {
            // Skipped forward past the point: done, even if no tick ever armed the window.
            endReplayWindow()
        }
        inFlightRelativeSeekTarget = targetTime
        seekGeneration += 1
        let generation = seekGeneration
        stallTracker.noteSeekOrLoad(at: Date())
        if let ap = aetherPlayer {
            await ap.seek(to: targetTime)
        } else {
            await player?.seek(to: CMTime(seconds: targetTime, preferredTimescale: 600))
        }
        stallTracker.noteSeekOrLoad(at: Date())
        // Only the newest seek clears it; an older one returning late must not
        // drop the base a newer one is still building on.
        if seekGeneration == generation { inFlightRelativeSeekTarget = nil }
        // Refresh the auto-hide timer when the chrome is up; a skip never summons it.
        if showControls { showControlsTemporarily() }
    }

    /// tvOS Settings > Video and Audio > Automatic Subtitles > Show on Skip Back.
    // Remedia: taken as on, the setting's default. No public API reads it, and the private function
    // AVKit reads it through is not looked up at run time: it has no header and no promise.
    private static let systemShowsSubtitlesOnSkipBack: () -> Bool = { true }

    /// Turns subtitles on until playback passes `point` (also opened by
    /// a skip back when the system's Show on Skip Back is on). Extends an open window.
    private func openCaptionWindow(until point: TimeInterval) {
        if let window = replayWindow {
            replayWindow = window.extended(to: point)
        } else {
            replayWindow = ReplayWindowLogic(invokedAt: point, priorSubtitleTrackId: currentSubtitleTrackId)
            if currentSubtitleTrackId == nil, let track = preferredReplaySubtitleTrack() {
                selectSubtitleTrackWithoutSaving(id: track.id, reloadsTranscode: false)
            }
        }
    }

    /// A full (non-forced) track in the spoken language, else any non-forced
    /// track, else the first (better to show something than nothing).
    private func preferredReplaySubtitleTrack() -> MediaTrack? {
        let full = subtitleTracks.filter { !$0.isForced }
        if let audio = audioTracks.first(where: { $0.id == currentAudioTrackId }) {
            let spoken = Set(languageCandidates(for: audio).map { $0.lowercased() })
            if let match = full.first(where: { track in
                languageCandidates(for: track).contains { spoken.contains($0.lowercased()) }
            }) { return match }
        }
        return full.first ?? subtitleTracks.first
    }

    /// Called from both the AVPlayer and Aether periodic time-observer
    /// sites alongside `checkMarkers(at:)`. Reverts the active replay
    /// window once playback passes its invocation point.
    private func tickReplayWindow(at time: TimeInterval) {
        guard let existing = replayWindow else { return }
        // Arm first: the window's backward seek happens asynchronously in a
        // Task, so a stale tick can land at/after invokedAt before the seek
        // actually takes effect. Only a tick observed below invokedAt proves
        // the seek landed; only then can a later pass back over invokedAt
        // count as a real revert trigger.
        let window = existing.observing(currentTime: time)
        replayWindow = window
        guard window.shouldRevert(currentTime: time) else { return }
        endReplayWindow()
    }

    /// Closes the replay window and turns off the subtitles it turned on.
    /// For a seek that leaves the window; a manual pick uses `clearReplayWindow`.
    func endReplayWindow() {
        guard let window = replayWindow else { return }
        replayWindow = nil
        if window.priorSubtitleTrackId == nil {
            selectSubtitleTrackWithoutSaving(id: nil, reloadsTranscode: false)
            updateCaptionsOnMute()
        }
    }

    /// Shows subtitles while tvOS's Show When Muted applies and puts the prior
    /// choice back after, unless the user picked meanwhile.
    private func updateCaptionsOnMute() {
        // Remedia: the log says what each reading of tvOS's flag found and did, once per change.
        let before = currentSubtitleTrackId
        defer {
            if aetherPlayer != nil || player != nil, let line = muteCaptionLog.line(
                item: itemGeneration, flagOn: systemCaptionsOnMute.isActive, tracks: subtitleTracks, before: before,
                after: currentSubtitleTrackId, shownForMute: captionsOnMute.shown?.track,
                onEngine: aetherPlayer != nil, listed: aetherLoadReturned || !subtitleTracks.isEmpty) {
                DiagLog.notice(.playback, line)
            }
        }
        guard aetherPlayer != nil else { return }
        if systemCaptionsOnMute.isActive {
            let audio = audioTracks.first { $0.id == currentAudioTrackId }
            if let id = captionsOnMute.activate(
                current: subtitleTracks.first { $0.id == currentSubtitleTrackId },
                tracks: subtitleTracks,
                preferredLanguage: CaptionsOnMuteLogic.language(of: TrackIntentStore.subtitleIntent(forShow: subtitleShow)),
                audioLanguage: audio?.languageCode ?? audio?.language
            ) {
                selectSubtitleTrackWithoutSaving(id: id, reloadsTranscode: false)
            }
        } else if let restore = captionsOnMute.deactivate(currentTrackId: currentSubtitleTrackId) {
            selectSubtitleTrackWithoutSaving(id: restore, reloadsTranscode: false)
        }
    }

    /// Clears any active replay window without reverting subtitles: a manual
    /// pick, teardown, or a new item whose tracks are not the window's.
    private func clearReplayWindow() {
        replayWindow = nil
    }

    /// Publishes the skip for the bar's glyph; with the controls hidden the bar shows alone (AVKit, 3.3s).
    private func showSeekIndicator(_ indicator: SeekIndicator) {
        seekIndicatorTimer?.invalidate()
        if !showControls { showsSkipBar = true }
        seekIndicator = indicator
        seekIndicatorTimer = Timer.scheduledTimer(withTimeInterval: 3.3, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.seekIndicator = nil
                self?.showsSkipBar = false
            }
        }
    }

    // MARK: - Scrubbing

    /// Start or advance scrub speed in given direction via ShuttleGrammar:
    /// click-and-hold enters at level 1, same-direction clicks bump up to the
    /// level 8 cap, opposite-direction clicks step down then cancel. The bar
    /// shows the level as AVKit's scan glyph; rates run 8x to 1536x.
    /// - Parameter forward: true for forward, false for backward
    func scrubInDirection(forward: Bool) {
        hidePausedPoster()

        let speedBefore = scrubSpeed
        let newSpeed = ShuttleGrammar.step(current: isScrubbing ? scrubSpeed : 0, clickForward: forward)
        if newSpeed == 0 {
            cancelScrub()
            return
        }

        if !isScrubbing {
            // Start scrubbing
            isScrubbing = true
            scrubTime = currentTime
            controlsTimer?.invalidate()
            loadThumbnail(for: scrubTime)
        }
        // Restart the shuttle timer on any 0 -> nonzero transition, not just
        // fresh-entry. A wheel tick mid-shuttle can zero scrubSpeed and stop
        // the timer while leaving isScrubbing true; without this, a later
        // hold re-enters shuttle with a live badge but a frozen playhead.
        // startScrubTimer() invalidates before rescheduling, so calling it
        // when already running is safe.
        if speedBefore == 0 && newSpeed != 0 {
            startScrubTimer()
        }
        scrubSpeed = newSpeed

        // Immediate jump on each press
        let jumpAmount: TimeInterval = forward ? 10 : -10
        scrubTime = max(0, min(duration, scrubTime + jumpAmount))
        loadThumbnail(for: scrubTime)
    }

    func startScrubbing() {
        isScrubbing = true
        scrubTime = currentTime
        scrubSpeed = 0
        controlsTimer?.invalidate()
        loadThumbnail(for: scrubTime)
    }

    /// Start swipe-based scrubbing (proportional, no speed acceleration)
    func startSwipeScrubbing() {
        hidePausedPoster()
        isScrubbing = true
        scrubTime = currentTime
        scrubSpeed = 0  // No direction-based speed for swipe scrubbing
        scrubStartTime = nil  // No time-based acceleration for swipe
        controlsTimer?.invalidate()
        loadThumbnail(for: scrubTime)
    }

    /// Update scrub position by a relative amount (for swipe gestures)
    /// - Parameter seconds: Amount to seek (positive = forward, negative = backward)
    func updateSwipeScrubPosition(by seconds: TimeInterval) {
        if !isScrubbing {
            startSwipeScrubbing()
        }
        scrubTime = max(0, min(duration, scrubTime + seconds))
        loadThumbnail(for: scrubTime)
    }

    /// Clickpad-ring rotation scrub; `seekDelta` is already converted from the rotation.
    func handleWheelScrub(by seekDelta: TimeInterval) {
        if !isScrubbing {
            hidePausedPoster()
            isScrubbing = true
            scrubTime = currentTime
            scrubSpeed = 0
            scrubStartTime = nil  // No time-based acceleration for wheel
            controlsTimer?.invalidate()
        } else if scrubSpeed != 0 {
            // A wheel tick arrived mid-shuttle. Cancel the timer-driven shuttle
            // and hand control to the wheel delta alone, same as
            // startSwipeScrubbing neutralizes speed for passive scrub.
            stopScrubTimer()
            scrubSpeed = 0
            scrubStartTime = nil
        }

        scrubTime = max(0, min(duration, scrubTime + seekDelta))
        loadThumbnail(for: scrubTime)

        wheelScrubbing = true
        startWheelScrubbingIdleTimer()
    }

    /// Resets the 0.8s idle timer that clears `wheelScrubbing` after
    /// rotation ticks stop arriving. A single Timer is reused (reset on
    /// each call) rather than accumulating one per rotation event.
    private func startWheelScrubbingIdleTimer() {
        wheelScrubbingTimer?.invalidate()
        wheelScrubbingTimer = Timer.scheduledTimer(withTimeInterval: wheelScrubbingIdleDelay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                // A finger resting on the ring keeps it up, as AVKit's does.
                if RemoteInputHandler.isRingJogging { self?.startWheelScrubbingIdleTimer(); return }
                self?.wheelScrubbing = false
            }
        }
    }

    private func stopWheelScrubbingTimer() {
        wheelScrubbingTimer?.invalidate()
        wheelScrubbingTimer = nil
        wheelScrubbing = false
    }

    func updateScrubPosition(_ time: TimeInterval) {
        scrubTime = max(0, min(duration, time))
        loadThumbnail(for: scrubTime)
    }

    func scrubRelative(by seconds: TimeInterval) {
        if !isScrubbing {
            startScrubbing()
        }
        scrubTime = max(0, min(duration, scrubTime + seconds))
        loadThumbnail(for: scrubTime)
    }

    /// Remedia: `thenPlays` is Select's. A scrub confirmed on a paused title plays from the scrubbed time.
    func commitScrub(thenPlays: Bool = false) async {
        stopScrubTimer()
        stopWheelScrubbingTimer()
        if isScrubbing {
            let resumes = thenPlays && playbackState == .paused   // Remedia: read before the seek, which changes it
            // Remedia: the same for a scrub committed on the title's end (`seekRelative`). The scrub is put away first.
            // And for Select on a paused title's scrub there: told to play at its end, the engine begins the title anew.
            if upNextCollapsed || resumes, MarkerSkipPolicy.outcome(isCredits: true, markerEnd: scrubTime, duration: duration) == .finish { cancelScrub(); return await finishPlayback() }
            endReplayWindow()
            await seek(to: scrubTime)
            isScrubbing = false
            scrubSpeed = 0
            scrubStartTime = nil
            scrubThumbnail = nil
            cancelEngineThumbnail()
            if resumes { resume() }   // Remedia
        }
    }

    func cancelScrub() {
        stopScrubTimer()
        stopWheelScrubbingTimer()
        isScrubbing = false
        scrubSpeed = 0
        scrubStartTime = nil
        scrubTime = currentTime
        scrubThumbnail = nil
        cancelEngineThumbnail()
        startControlsHideTimer()
    }

    private func startScrubTimer() {
        scrubTimer?.invalidate()
        scrubTimer = Timer.scheduledTimer(withTimeInterval: scrubUpdateInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor [weak self] in
                self?.updateScrubFromTimer()
            }
        }
    }

    private func stopScrubTimer() {
        scrubTimer?.invalidate()
        scrubTimer = nil
    }

    private func updateScrubFromTimer() {
        guard isScrubbing, scrubSpeed != 0 else { return }

        let direction: TimeInterval = scrubSpeed > 0 ? 1 : -1
        // ShuttleGrammar.rate(forLevel:) is content-seconds per REAL-second;
        // scale by the timer's actual firing interval to get the per-tick advance.
        let secondsPerSecond = ShuttleGrammar.rate(forLevel: scrubSpeed)
        let secondsPerTick = secondsPerSecond * scrubUpdateInterval

        let newTime = scrubTime + (secondsPerTick * direction)
        scrubTime = max(0, min(duration, newTime))

        // Stop at boundaries
        if scrubTime <= 0 || scrubTime >= duration {
            scrubSpeed = 0
            scrubStartTime = nil
            stopScrubTimer()
        }

        loadThumbnail(for: scrubTime)
    }

    private func loadThumbnail(for time: TimeInterval) {
        if case .provider(let playback) = source {
            // Remedia: the newest step is the next asked for, and a picture for a scrub that is over is not shown.
            providerScrubPreviews.want(time, for: playback, engine: aetherPlayer != nil) { [weak self] still, time in
                guard let self, self.isScrubbing else { return }
                if let still {
                    self.scrubThumbnail = UIImage(cgImage: still)
                } else {
                    self.loadEngineThumbnail(for: time)
                }
            }
        }
    }

    /// Latest wins: while a decode runs, only the newest scrub time is kept,
    /// and the frame that comes back shows even if the scrub has moved on,
    /// since it is the nearest still there is.
    private func loadEngineThumbnail(for time: TimeInterval) {
        pendingEngineThumbnailTime = time
        guard engineThumbnailTask == nil, let player = aetherPlayer else { return }
        engineThumbnailTask = Task { [weak self] in
            while !Task.isCancelled, let self, self.isScrubbing,
                  let wanted = self.pendingEngineThumbnailTime {
                self.pendingEngineThumbnailTime = nil
                let frame = await player.scrubFrame(atSeconds: wanted)
                if !Task.isCancelled, self.isScrubbing, let frame {
                    self.scrubThumbnail = UIImage(cgImage: frame)
                }
            }
            // A cancelled loop was already replaced by cancelEngineThumbnail.
            if !Task.isCancelled { self?.engineThumbnailTask = nil }
        }
    }

    private func cancelEngineThumbnail() {
        providerScrubPreviews.stop()   // Remedia: the server's picture too
        engineThumbnailTask?.cancel()
        engineThumbnailTask = nil
        pendingEngineThumbnailTime = nil
    }

    /// Chapter start times in seconds, derived from the item's chapter metadata.
    var chapterStartTimes: [TimeInterval] {
        (metadata.Chapter ?? []).compactMap { chapter in
            chapter.startTimeOffset.map { TimeInterval($0) / 1000.0 }
        }
    }

    /// Snap the scrub position to the next chapter boundary in the
    /// direction of travel (shuttle direction; forward when idle).
    func chapterSnap() {
        guard isScrubbing else { return }
        let forward = scrubSpeed >= 0
        guard let target = ChapterNavigator.snapTarget(
            from: scrubTime, chapterStarts: chapterStartTimes, forward: forward) else { return }
        scrubTime = min(max(0, target), duration)
        loadThumbnail(for: scrubTime)
    }

    /// Drop the outgoing item's scrub pictures. Safe to call when nothing is cached; a
    /// later scrub fetches them again.
    private func releaseThumbnailCache() {
        providerScrubPreviews.clear()
    }

    // MARK: - Track Selection

    func selectAudioTrack(id: Int) {
        // Delegate the actual pipeline switch to the auto-selection helper,
        // then persist the user's explicit choice as the saved preference so
        // future playback sessions restore it.
        selectAudioTrackWithoutSaving(id: id)

        // Picking what the intent already chooses (Original's main track) leaves it alone.
        if let track = audioTracks.first(where: { $0.id == id }) {
            TrackIntentStore.recordAudioPick(track, in: audioTracks, forShow: subtitleShow)
        }
        // Foreign Audio follows the new language, unless subtitles were turned off for this title.
        if case .foreignAudio = showSubtitleIntent, !subtitlesPickedOff {
            applyGlobalSubtitleIntent()
        }
    }

    /// Select audio track without saving preference (for auto-selection)
    private func selectAudioTrackWithoutSaving(id: Int) {
        if let ap = aetherPlayer {
            ap.selectAudioTrack(id: id)
            currentAudioTrackId = id
            return
        }
        let changed = id != currentAudioTrackId
        currentAudioTrackId = id
        if changed { reloadTranscodeForTrackChange() }
    }

    func selectSubtitleTrack(id: Int?) {
        // User picked a track manually: their choice wins over any active
        // replay window (no later revert-to-prior-track).
        clearReplayWindow()
        if aetherPlayer != nil, systemCaptionsOnMute.isActive { captionsOnMute.userPicked() }

        // Delegate the actual pipeline switch to the auto-selection helper,
        // then persist the user's explicit choice as the saved preference so
        // future playback sessions restore it.
        selectSubtitleTrackWithoutSaving(id: id)
        // Off holds for this title even where the saved mode would show subtitles.
        subtitlesPickedOff = id == nil

        // Generated subtitles save no preference; they carry on through this session's next items.
        guard id != Self.generatedSubtitleId else {
            generatedSubtitlesPickedOn = metadata.ratingKey
            return
        }
        TrackIntentStore.setSubtitleIntent(.afterPick(
            id.flatMap { id in subtitleTracks.first { $0.id == id } },
            replacing: showSubtitleIntent, audioLanguage: playingAudioLanguage), forShow: subtitleShow)
    }

    // MARK: - Subtitle Search

    /// Whether the menu offers "Search for Subtitles": the server's rights and providers decide.
    @Published private(set) var subtitleSearchAvailable = false

    private var subtitleSearcher: (any SubtitleSearching)? {
        switch source {
        case .provider(let playback):
            ProviderSubtitleSearch(provider: playback.provider, ref: playback.item.ref)
        }
    }

    func refreshSubtitleSearchAvailability() async {
        let generation = itemGeneration
        let available = await subtitleSearcher?.isAvailable() ?? false
        guard generation == itemGeneration else { return }
        subtitleSearchAvailable = available
    }

    func searchSubtitles() async throws -> [SubtitleSearchResult] {
        let language = SubtitleSearchLanguage.alpha2(
            preferred: showSubtitleIntent.language, device: TrackLanguage.device)
        return try await subtitleSearcher?.search(language: language) ?? []
    }

    /// Downloads `result`, waits for the server to list it, then reloads at the
    /// playhead with it on. A reload re-registers every sidecar in the server's order,
    /// which `TrackMerge` pairs on; adding one to the live engine would not.
    func installSubtitle(_ result: SubtitleSearchResult) async {
        guard let searcher = subtitleSearcher else { return }
        let generation = itemGeneration
        var tracks = currentServerTrackIDs()
        let known = Set(serverSubtitleTracksFromMetadata().map(\.id))
        showCompatibilityNotice(String(localized: "Downloading Subtitles…"))
        do {
            try await searcher.download(result)
            let arrived: MediaTrack?
            if let search = searcher as? ProviderSubtitleSearch {
                arrived = try await installedProviderSubtitle(search, known: known, generation: generation)
            } else {
                arrived = nil
            }
            guard generation == itemGeneration else { return }
            guard let arrived else { return showCompatibilityNotice(String(localized: "Subtitles Didn't Arrive")) }
            TrackIntentStore.setSubtitleIntent(.afterPick(
                arrived, replacing: showSubtitleIntent, audioLanguage: playingAudioLanguage), forShow: subtitleShow)
            tracks.subtitle = .track(arrived.id)
            hideCompatibilityNotice()
            enqueueStreamWork { vm in
                await vm.reloadStream(toOriginal: vm.aetherPlayer != nil, reason: "subtitle_download",
                                      tracks: tracks, restoring: vm.planSnapshot)
            }
        } catch {
            if isCancellationError(error) || generation != itemGeneration { return }
            showCompatibilityNotice(String(localized: "Couldn't Download Subtitles"))
        }
    }

    /// Waits for the sidecar to show on the item: its refreshed detail replaces the playing one.
    private func installedProviderSubtitle(_ search: ProviderSubtitleSearch, known: Set<Int>, generation: Int) async throws -> MediaTrack? {
        guard case .provider(var playback) = source else { return nil }
        let sourceID = playback.stream.source.id
        guard let (detail, trackID) = try await search.detailWithNewSubtitle(sourceID: sourceID, known: known),
              generation == itemGeneration,
              let file = detail.mediaSources.first(where: { $0.id == sourceID }) ?? detail.mediaSources.first
        else { return nil }
        playback.detail = detail
        source = .provider(playback)
        metadata = ProviderPlaybackMetadata.make(detail: detail, source: file, extras: playback.extras)
        return serverSubtitleTracksFromMetadata().first { $0.id == trackID }
    }

    /// Native (AVKit) subtitle picker bridge. Track ids ARE engine indices on
    /// the aether route, so a pick from the native picker is the same value our
    /// own picker produces — just forward it.
    func selectAetherSubtitleTrackFromNativePicker(aetherTrackId: Int?) {
        guard aetherPlayer != nil else { return }
        selectSubtitleTrack(id: aetherTrackId)
    }

    /// Whether we've already applied track preferences for this playback session
    private var hasAppliedSubtitlePreference = false
    /// Off was picked for this title, before or during play: the generated
    /// fallback and Foreign Audio's re-resolve stay away.
    private var subtitlesPickedOff = false
    private var hasAppliedAudioPreference = false

    /// Pre-play track selections passed in from the item-detail picker.
    /// Override the saved-preference auto-apply on first track population
    /// — explicit user choice wins over remembered language preferences.
    /// Cleared after consumption so subsequent re-applications fall back
    /// to the preference managers.
    private var initialAudioTrackId: Int?
    private var initialSubtitleSelection: InitialSubtitleSelection = .auto

    /// Rebuild `audioTracks` / `subtitleTracks`.
    ///
    /// On aether, `TrackMerge` folds the server's labels into the engine's tracks, so ids
    /// are engine indices. On hls, the tracks and ids are the server's as-is.
    /// Called from the engine's track publishers too, since either side can arrive first.
    private func updateTrackLists() {
        let previousSubtitleCount = subtitleTracks.count
        let previousAudioCount = audioTracks.count
        // Fresh track ids: a mute session from the old list no longer applies.
        if previousSubtitleCount == 0 { captionsOnMute = CaptionsOnMuteLogic() }

        let serverStreams = metadata.Media?.first?.Part?.first?.Stream ?? []
        let serverAudio = serverStreams.filter { $0.isAudio }.map { MediaTrack(from: $0) }
        let serverSubs = serverStreams.filter { $0.isSubtitle }.map { MediaTrack(from: $0) }

        if let ap = aetherPlayer {
            // Engine list drives membership; the server supplies the labels. Until the
            // engine reports (empty list), leave the current tracks alone rather
            // than publishing the server's list, whose ids the engine can't accept.
            if !ap.audioTracks.isEmpty {
                audioTracks = TrackMerge.mergeAudio(engine: ap.audioTracks, server: serverAudio)
            }
            if !ap.subtitleTracks.isEmpty {
                subtitleTracks = TrackMerge.mergeSubtitles(engine: ap.subtitleTracks, server: serverSubs)
            }
            // Re-read every call: the engine renumbers its tracks mid-session
            // (an audio switch rebuilds them), so its active index is authoritative.
            // Remedia: only while the engine still says so (`subtitleTrackIdNow`).
            if silentSubtitleTrackId == nil, !showsGeneratedSubtitles, let active = ap.activeSubtitleTrackId,
               active == ap.subtitleTrackIdNow {
                currentSubtitleTrackId = active
            }
            if let active = ap.activeAudioTrackId {
                currentAudioTrackId = active
            }
        } else {
            audioTracks = serverAudio
            subtitleTracks = serverSubs

            // HLS route: seed the current ids from what the transcode was started
            // with, else from the server's stream flags.
            if previousAudioCount == 0 {
                currentAudioTrackId = transcodeTrackIDs?.audio
                    ?? serverStreams.first(where: { $0.isAudio && $0.selected == true })?.id
                    ?? serverAudio.first(where: { $0.isDefault })?.id
                    ?? serverAudio.first?.id
            }
            if previousSubtitleCount == 0 {
                if let subtitle = transcodeTrackIDs?.subtitle {
                    currentSubtitleTrackId = subtitle.trackID
                } else {
                    currentSubtitleTrackId = serverStreams.first(where: { $0.isSubtitle && $0.selected == true })?.id
                        ?? serverSubs.first(where: { $0.isForced })?.id
                        ?? serverSubs.first(where: { $0.isDefault })?.id
                }
            }
        }

        // Apply remembered intent once, when each list first has content.
        if !hasAppliedAudioPreference, !audioTracks.isEmpty, previousAudioCount == 0 {
            hasAppliedAudioPreference = true
            applyAudioPreference()
        }
        if !hasAppliedSubtitlePreference, !subtitleTracks.isEmpty, previousSubtitleCount == 0 {
            hasAppliedSubtitlePreference = true
            applySubtitlePreference()
        }
        syncSilentSubtitleRead()
        updateCaptionsOnMute()
    }

    /// The server's `selected` audio stream when it outranks the global intent: a
    /// per-item pick (selected but not the file default), or, with no audio
    /// language set in the app, the server's pick from the account's language.
    private var serverChosenAudioStreamId: Int? {
        TrackIntentResolver.serverChosenAudioStreamID(in: metadata.Media?.first?.Part?.first?.Stream ?? [],
                                                    hasAudioIntent: TrackIntentStore.audioIntent(forShow: subtitleShow) != nil)
    }

    /// Apply saved audio preference, in the numbered priority below. Every tier
    /// selects explicitly, even when the id already matches: direct play does
    /// not reliably start on the persisted selection.
    private func applyAudioPreference() {
        // 1. Pre-play picker (this session). Its id is a `TitleStream` id.
        if let id = initialAudioTrackId {
            initialAudioTrackId = nil
            if let track = audioTrackMatchingServerStreamId(id) {
                selectAudioTrackWithoutSaving(id: track.id)
                return
            }
        }

        // 2. The server's choice (see `serverChosenAudioStreamId`).
        if let selectedId = serverChosenAudioStreamId,
           let track = audioTrackMatchingServerStreamId(selectedId) {
            selectAudioTrackWithoutSaving(id: track.id)
            return
        }

        // 3. Global audio intent (defaults to English when nothing stored).
        //    Excludes commentary / audio-description tracks from every
        //    automatic tier — see TrackIntentResolver.resolveAudio.
        if let match = TrackIntentResolver.resolveAudio(
            intent: showAudioIntent,
            in: audioTracks
        ) {
            selectAudioTrackWithoutSaving(id: match.id)
            return
        }

        // 4. Fallback: the current track.
        if let id = currentAudioTrackId,
           audioTracks.contains(where: { $0.id == id }) {
            selectAudioTrackWithoutSaving(id: id)
        }
    }

    /// Apply saved subtitle preference
    private func applySubtitlePreference() {
        // 1. Pre-play picker selection (this session); `.auto` falls through.
        switch initialSubtitleSelection {
        case .off:
            initialSubtitleSelection = .auto
            subtitlesPickedOff = true
            selectSubtitleTrackWithoutSaving(id: nil)
            return
        case .track(let id):
            // Pre-play picker id is a `TitleStream` id (it runs before any engine
            // exists): resolve it positionally onto the merged list.
            initialSubtitleSelection = .auto
            if let track = subtitleTrackMatchingServerStreamId(id) {
                selectSubtitleTrackWithoutSaving(id: track.id)
                return
            }
        case .auto:
            break
        }

        // Generated subtitles carry on to the next item; preferRealSubtitlesOverGenerated decides.
        guard !showsGeneratedSubtitles else { return }

        // 2. The server's per-item selection. A `selected: true` stream
        //    that's neither the default nor the forced one wins over the
        //    global intent, where `serverSelectedSubtitleMayOverride` allows.
        let serverSubStreams = (metadata.Media?.first?.Part?.first?.Stream ?? []).filter { $0.isSubtitle }
        if let selectedId = serverSubStreams.first(where: { $0.selected == true })?.id,
           let track = subtitleTrackMatchingServerStreamId(selectedId),
           !track.isDefault, !track.isForced,
           TrackIntentResolver.serverSelectedSubtitleMayOverride(
               track, intent: showSubtitleIntent
           ) {
            selectSubtitleTrackWithoutSaving(id: track.id)
            return
        }

        applyGlobalSubtitleIntent()
    }

    /// The playing audio track's language, for Foreign Audio.
    private var playingAudioLanguage: String? {
        let audio = audioTracks.first { $0.id == currentAudioTrackId }
        return audio?.languageCode ?? audio?.language
    }

    private func applyGlobalSubtitleIntent() {
        // 3. Global subtitle intent, read only: no match means off for this
        //    title, and the stored intent is kept. Only a user pick writes it.
        if let match = TrackIntentResolver.resolveSubtitle(intent: showSubtitleIntent,
                                                           in: subtitleTracks, audioLanguage: playingAudioLanguage) {
            selectSubtitleTrackWithoutSaving(id: match.id)
        } else {
            selectSubtitleTrackWithoutSaving(id: nil)
        }
    }

    /// Select a subtitle track without persisting intent (auto-selection).
    ///
    /// No id translation: on the aether route `subtitleTracks` ids ARE engine
    /// stream indices (see `TrackMerge`), so the id dispatches straight through.
    /// `reloadsTranscode` false keeps a transient change (the replay window) from restarting a transcode.
    private func selectSubtitleTrackWithoutSaving(id: Int?, reloadsTranscode: Bool = true) {
        let generated = id == Self.generatedSubtitleId
        let wasGenerated = showsGeneratedSubtitles
        if generated || wasGenerated && id == nil {
            // The engine's one selection stays with the filter's unseen read; only a shown track leaves it.
            if !wasGenerated, currentSubtitleTrackId != nil { aetherPlayer?.selectSubtitleTrack(id: nil) }
        } else {
            aetherPlayer?.selectSubtitleTrack(id: id)
        }
        let changed = id != currentSubtitleTrackId
        currentSubtitleTrackId = id
        if generated {
            SpeechModelStore.shared.prepare()
            aetherSubtitleModel.update(cues: generatedCues())
        } else if wasGenerated {
            aetherSubtitleModel.update(cues: engineCues)
        }
        syncSilentSubtitleRead()
        if changed, reloadsTranscode, aetherPlayer == nil {
            reloadTranscodeForTrackChange()
        }
    }

    private func serverAudioTracksFromMetadata() -> [MediaTrack] {
        metadata.Media?.first?.Part?.first?.Stream?
            .filter { $0.isAudio }
            .map { MediaTrack(from: $0) } ?? []
    }

    private func serverSubtitleTracksFromMetadata() -> [MediaTrack] {
        metadata.Media?.first?.Part?.first?.Stream?
            .filter { $0.isSubtitle }
            .map { MediaTrack(from: $0) } ?? []
    }

    // MARK: - Server stream id -> merged track
    //
    // The pre-play picker and the server's `selected` flag speak `TitleStream` ids. On
    // aether, join on the container stream index; sidecars pair by order.

    private func audioTrackMatchingServerStreamId(_ id: Int) -> MediaTrack? {
        // HLS route: the merged list IS the server's list, so the id matches directly.
        guard aetherPlayer != nil else {
            return audioTracks.first { $0.id == id }
        }
        // Aether route: join on the container stream index, the key both sides
        // carry (see TrackMerge).
        guard let streamIndex = serverAudioTracksFromMetadata()
            .first(where: { $0.id == id })?.streamIndex else { return nil }
        return audioTracks.first { $0.streamIndex == streamIndex }
    }

    private func subtitleTrackMatchingServerStreamId(_ id: Int) -> MediaTrack? {
        guard aetherPlayer != nil else {
            return subtitleTracks.first { $0.id == id }
        }
        return TrackMerge.engineTrack(forServer: id, engine: subtitleTracks, server: serverSubtitleTracksFromMetadata())
    }

    // MARK: - Controls Visibility

    func showControlsTemporarily() {
        showControls = true
        startControlsHideTimer()
        hidePausedPoster()
    }

    /// Enter transport-control focus mode. Called on every focus landing in the
    /// rail, so it also restarts the auto-hide timer.
    func enterControlsFocus() {
        guard showControls, !isScrubbing, postVideoState == .hidden else { return }
        controlsFocusActive = true
        startControlsHideTimer()
    }

    /// Leave transport-control focus mode; controls stay visible and
    /// the auto-hide timer restarts.
    func exitControlsFocus() {
        guard controlsFocusActive else { return }
        controlsFocusActive = false
        startControlsHideTimer()
    }

    private func startControlsHideTimer() {
        // Only an open rail panel suspends auto-hide. Do not gate on
        // `controlsFocusActive`: it is true whenever the rail is up.
        guard !isRailPanelOpen else { return }
        controlsTimer?.invalidate()
        controlsTimer = Timer.scheduledTimer(withTimeInterval: controlsHideDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            let isPlaying = MainActor.assumeIsolated { self.playbackState == .playing }   // a timer on the main run loop
            Task { @MainActor [weak self] in
                guard let self, isPlaying else { return }
                // Re-check at FIRE time: a panel can open after the timer was
                // already armed. The arm-time guard alone leaves that timer running.
                guard !self.isRailPanelOpen else { return }
                withAnimation(.easeOut(duration: 0.3)) {
                    self.showControls = false
                }
                // Remedia: a scrub nobody confirmed or cancelled goes with the controls, and the title stays where
                // it is: its seek bar had no end while the title played. One that still moves keeps beginning this time (`scrubTime`).
                if self.isScrubbing { self.cancelScrub() }
            }
        }
    }

    // MARK: - Compatibility Notice

    private func showCompatibilityNotice(_ message: String) {
        compatibilityNotice = message
        compatibilityNoticeTimer?.invalidate()
        compatibilityNoticeTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.compatibilityNotice = nil }   // a timer on the main run loop
        }
    }

    private func hideCompatibilityNotice() {
        compatibilityNoticeTimer?.invalidate()
        compatibilityNoticeTimer = nil
        compatibilityNotice = nil
    }

    // MARK: - Paused Poster Timer

    /// Arms the pause screen's tiers (`pauseScreenSchedule`). No-ops while a rail
    /// panel is open (`isRailPanelOpen`): the pause screen is full-screen and
    /// would show through/around the panel.
    private func startPausedPosterTimer() {
        guard !isRailPanelOpen, !holdsPauseScreen else { return }
        pausedPosterTimers.forEach { $0.invalidate() }
        pausedPosterTimers = Self.pauseScreenSchedule.map { step in
            Timer.scheduledTimer(withTimeInterval: step.delay, repeats: false) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.playbackState == .paused, !self.isRailPanelOpen else { return }
                    self.pausePresentation = step.tier
                    // The rail goes unfocusable under the pause screen; hand focus back to
                    // the content anchor so arrows and Select still reach the player.
                    self.controlsFocusActive = false
                }
            }
        }
    }

    /// Cancel the pause-screen timers and drop back to the live frame.
    private func cancelPausedPosterTimer() {
        pausedPosterTimers.forEach { $0.invalidate() }
        pausedPosterTimers = []
        if pausePresentation != .frame { pausePresentation = .frame }
    }

    /// Any control input drops the pause screen; while paused, its timer restarts from now.
    func hidePausedPoster() {
        cancelPausedPosterTimer()
        if playbackState == .paused { startPausedPosterTimer() }
    }

    /// Back from the pause screen: the bare paused frame, and the pause screen
    /// stays down until playback resumes and pauses again.
    func dismissPauseScreen() {
        cancelPausedPosterTimer()
    }

    // MARK: - Marker Detection & Skipping

    /// How many seconds before a marker to show the skip button
    private let markerPreviewTime: TimeInterval = 5.0

    /// Check if current time is within a marker range (or approaching one)
    /// Also triggers post-video summary at credits marker or 45s before end
    private func checkMarkers(at time: TimeInterval) {
        // Don't check while scrubbing or if post-video already showing
        guard !isScrubbing, postVideoState == .hidden else { return }

        // Remedia: a marker whose time is over no longer has the button, though another marker's time is on.
        // "Skip Recap" stayed through an intro that followed its recap, and Select went back to the recap's end.
        if let active = activeMarker, time >= active.endTimeSeconds { activeMarker = nil; showSkipButton = false; userDeclinedAutoSkip = false; cancelSkipCountdownTimer() }
        // Remedia: the log says once what markers a title has, each time they change.
        let saying = duration > 0 ? RemediaMarkers.line(metadata.Marker ?? [], duration: duration) : nil
        if let saying, saying != remediaMarkersSaid { remediaMarkersSaid = saying; RemediaMarkers.note(saying) }

        // Check recap markers first — a recap precedes the intro in an episode.
        for recap in metadata.recapMarkers {
            guard let recapId = recap.id else { continue }
            guard recap.endTimeSeconds > recap.startTimeSeconds else { continue }
            guard RemediaMarkers.readsAsRecap(recap, duration: duration) else { continue }   // Remedia: past the middle, no recap

            let previewStart = max(0, recap.startTimeSeconds - markerPreviewTime)

            // Reset skip flag if the user rewound before the marker (same
            // starts-at-0 special case as the intro marker below).
            if skippedRecapIds.contains(recapId) {
                if time < previewStart {
                    skippedRecapIds.remove(recapId)
                } else if previewStart == 0 && time < recap.startTimeSeconds + 1.0 && activeMarker == nil {
                    skippedRecapIds.remove(recapId)
                }
            }

            if time >= previewStart && time < recap.endTimeSeconds {
                handleRecapMarkerActive(recap, currentTime: time)
                return
            }
        }

        // Check intro marker (show 5 seconds early)
        if let intro = metadata.introMarker {
            // Skip malformed markers where end time is not after start time
            guard intro.endTimeSeconds > intro.startTimeSeconds else {
                // Invalid marker data - skip this check
                return
            }

            let previewStart = max(0, intro.startTimeSeconds - markerPreviewTime)

            // Reset skip flag if user rewound before the marker preview window.
            // Special case: when intro starts at 0 (previewStart is also 0), we reset if:
            // 1. User is at the very beginning (within 1 second of start), AND
            // 2. We've already left the marker region (activeMarker is nil)
            // This allows re-triggering after seeking back without causing repeated skips
            // during initial playback.
            if hasSkippedIntro || userDeclinedAutoSkip {
                if time < previewStart {
                    hasSkippedIntro = false
                    userDeclinedAutoSkip = false
                    // Cancel any running countdown
                    cancelSkipCountdownTimer()
                } else if previewStart == 0 && time < intro.startTimeSeconds + 1.0 && activeMarker == nil {
                    hasSkippedIntro = false
                    userDeclinedAutoSkip = false
                    cancelSkipCountdownTimer()
                }
            }

            if time >= previewStart && time < intro.endTimeSeconds {
                handleMarkerActive(intro, isIntro: true, currentTime: time)
                return
            }
        }

        // Check credits markers - can have multiple (e.g., mid-credits and post-credits)
        // Trigger post-video when the Up Next credits marker starts
        let upNextCredits = MarkerRules.upNextCredits(metadata.creditsMarkers, duration: duration)
        for credits in metadata.creditsMarkers {
            guard let creditsId = credits.id else { continue }

            // Skip malformed markers
            guard credits.endTimeSeconds > credits.startTimeSeconds else { continue }

            let previewStart = max(0, credits.startTimeSeconds - markerPreviewTime)
            let creditsAreValid = MarkerRules.readsAsEndCredits(credits, duration: duration)

            // Reset skip flag if user rewound before the marker
            if skippedCreditsIds.contains(creditsId) {
                if time < previewStart {
                    skippedCreditsIds.remove(creditsId)
                } else if previewStart == 0 && time < credits.startTimeSeconds + 1.0 && activeMarker == nil {
                    skippedCreditsIds.remove(creditsId)
                }
            }

            // Reset post-video trigger if rewound before the Up Next credits
            if let upNextCredits,
               time < max(0, upNextCredits.startTimeSeconds - markerPreviewTime) {
                if hasTriggeredPostVideo { hasTriggeredPostVideo = false }
                if upNextCollapsed { upNextCollapsed = false }
            }

            // Show skip button from the exact credits marker start (no 5s
            // preview lead-in) through the end of the credits — consistent with
            // the native Up Next card, which presents at the marker start. Only
            // show if the credits marker is in a valid position.
            if creditsAreValid && time >= credits.startTimeSeconds && time < credits.endTimeSeconds {
                handleCreditsMarkerActive(credits, currentTime: time)

                // Trigger post-video summary when FIRST credits marker actually starts
                // (skip button will be hidden by UI when postVideoState != .hidden)
                if credits.id == upNextCredits?.id, opensUpNextAtCredits,
                   time >= credits.startTimeSeconds && !hasTriggeredPostVideo {
                    hasTriggeredPostVideo = true
                    triggerPostVideoTransition()
                }
                return
            }
        }

        // Check commercial markers
        for commercial in metadata.commercialMarkers {
            guard let commercialId = commercial.id else { continue }

            // Skip malformed markers
            guard commercial.endTimeSeconds > commercial.startTimeSeconds else { continue }

            let previewStart = max(0, commercial.startTimeSeconds - markerPreviewTime)

            // Reset skip flag if user rewound before the marker
            // Same special case handling for commercials starting at 0 as intro markers
            if skippedCommercialIds.contains(commercialId) {
                if time < previewStart {
                    skippedCommercialIds.remove(commercialId)
                } else if previewStart == 0 && time < commercial.startTimeSeconds + 1.0 && activeMarker == nil {
                    skippedCommercialIds.remove(commercialId)
                }
            }

            if time >= previewStart && time < commercial.endTimeSeconds {
                handleCommercialMarkerActive(commercial, currentTime: time)
                return
            }
        }

        // No credits markers: Up Next opens one countdown before the end, so autoplay lands at the
        // end. Countdown off opens it at the end. At least 85% watched, for short videos.
        // Remedia: with no marker, a chapter named for the credits opens Up Next there, and a film with nothing
        // to go by is guessed three minutes from its end, unless a list counts down to start the next title.
        let chapter = metadata.creditsMarkers.isEmpty && duration > 0
            ? RemediaMarkers.creditsStart(metadata.Chapter ?? [], duration: duration) : nil
        if metadata.creditsMarkers.isEmpty && (duration > 60 || chapter != nil) && opensUpNextAtCredits {
            let guessed = metadata.type == "movie" && (playQueue == nil || RemediaCollectionQueue.asks(playQueue))
                ? RemediaMarkers.guessedCreditsStart(ofAFilmLasting: duration) : nil
            let triggerTime = chapter ?? min(guessed ?? .infinity, duration - TimeInterval(autoplayCountdownSetting))
            let minCompletionTime = chapter == nil ? duration * 0.85 : 0  // At least 85% watched

            // Reset flag if user rewound before trigger point
            if time < triggerTime - 10 && hasTriggeredPostVideo {
                hasTriggeredPostVideo = false
                upNextCollapsed = false
            }

            // Only trigger if we're both near the end AND have watched most of the content
            if time >= triggerTime && time >= minCompletionTime && !hasTriggeredPostVideo {
                hasTriggeredPostVideo = true
                triggerPostVideoTransition()
                return
            }
        }

        // No active marker: clear the pill and reset the per-marker auto-skip
        // decline/countdown so the next marker starts fresh.
        if activeMarker != nil {
            activeMarker = nil
            showSkipButton = false
            userDeclinedAutoSkip = false
            cancelSkipCountdownTimer()
        }
    }

    /// Handle when playback enters an intro marker range (or preview window)
    /// Auto-skip only triggers when actually inside the marker (at or past startTimeSeconds),
    /// not during the 5-second preview window before the marker starts.
    /// When auto-skip is enabled, shows a countdown to give user a chance to cancel.
    private func handleMarkerActive(_ marker: TitleMarker, isIntro: Bool, currentTime: TimeInterval) {
        // Off in Settings: no pill and no auto-skip.
        let mode = MarkerSkipMode.current(for: "intro")
        guard mode != .off else { return }
        let autoSkipIntro = mode == .automatic

        // Only auto-skip when actually inside the marker (not during preview window)
        // This keeps to the marker's exact timing and doesn't cut off content
        let insideMarker = currentTime >= marker.startTimeSeconds

        // Auto-skip with a visible countdown when the setting is on. Show the
        // pill first so the countdown has something to render "· N" onto.
        if isIntro && autoSkipIntro && !hasSkippedIntro && insideMarker && !userDeclinedAutoSkip {
            if activeMarker == nil {
                activeMarker = marker
                showSkipButton = true
            }
            if skipCountdownTimer == nil && skipCountdownSeconds == 0 {
                startSkipCountdown(for: marker)
            }
            return
        }

        // Show skip button if not already skipped
        if !hasSkippedIntro && activeMarker == nil {
            activeMarker = marker
            showSkipButton = true
        }
    }

    /// Start the auto-skip countdown for `marker`. Shared by intro/credits/ads;
    /// at 0 it funnels through `skipMarker` (which marks the right skipped set
    /// per type). The pill shows a live "· N" suffix while this runs.
    private func startSkipCountdown(for marker: TitleMarker) {
        skipCountdownSeconds = skipCountdownDelaySeconds

        skipCountdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            // The timer is on the main run loop, and the task below runs there too.
            nonisolated(unsafe) let timer = timer
            Task { @MainActor in
                guard let self = self else {
                    timer.invalidate()
                    return
                }

                self.skipCountdownSeconds -= 1

                if self.skipCountdownSeconds <= 0 {
                    timer.invalidate()
                    self.skipCountdownTimer = nil
                    self.skipCountdownSeconds = 0
                    await self.skipMarker(marker)
                }
            }
        }
    }

    /// Tear down the countdown timer without marking the marker declined —
    /// used by seek-back resets and when the active marker clears.
    private func cancelSkipCountdownTimer() {
        skipCountdownTimer?.invalidate()
        skipCountdownTimer = nil
        skipCountdownSeconds = 0
    }

    /// Cancel the auto-skip countdown (user pressed Menu during the countdown).
    /// Leaves the manual pill up but declines auto-skip for the current marker.
    /// Menu on the floating pill: hide it until the next marker; the controls still offer it.
    func dismissSkipPill() {
        skipPillDismissed = true
    }

    func cancelSkipCountdown() {
        guard skipCountdownTimer != nil || skipCountdownSeconds > 0 else { return }

        cancelSkipCountdownTimer()
        userDeclinedAutoSkip = true  // Don't restart the countdown for this marker
    }

    /// Handle when playback enters a credits marker range (or preview window)
    /// Auto-skip only triggers when actually inside the marker (at or past startTimeSeconds).
    private func handleCreditsMarkerActive(_ marker: TitleMarker, currentTime: TimeInterval) {
        // The pill is Up Next's while it's folded there; no credits skip or auto-skip.
        guard let creditsId = marker.id, !upNextCollapsed else { return }

        guard CreditsBehavior.current().showsSkipPill else { return }

        // Credits never auto-skip; the pill is manual.
        if !skippedCreditsIds.contains(creditsId) && activeMarker == nil {
            activeMarker = marker
            showSkipButton = true
        }
    }

    /// Handle when playback enters a recap marker range (or preview window),
    /// the same as the other marker kinds.
    private func handleRecapMarkerActive(_ marker: TitleMarker, currentTime: TimeInterval) {
        guard let recapId = marker.id else { return }

        let mode = MarkerSkipMode.current(for: "recap")
        guard mode != .off else { return }
        let autoSkipRecap = mode == .automatic

        // Only auto-skip when actually inside the marker (not during preview window)
        let insideMarker = currentTime >= marker.startTimeSeconds

        // Auto-skip with a visible countdown when the setting is on.
        if autoSkipRecap && !skippedRecapIds.contains(recapId) && insideMarker && !userDeclinedAutoSkip {
            if activeMarker == nil {
                activeMarker = marker
                showSkipButton = true
            }
            if skipCountdownTimer == nil && skipCountdownSeconds == 0 {
                startSkipCountdown(for: marker)
            }
            return
        }

        // Show skip button if not already skipped
        if !skippedRecapIds.contains(recapId) && activeMarker == nil {
            activeMarker = marker
            showSkipButton = true
        }
    }

    /// Handle when playback enters a commercial marker range (or preview window)
    /// Auto-skip only triggers when actually inside the marker (at or past startTimeSeconds).
    private func handleCommercialMarkerActive(_ marker: TitleMarker, currentTime: TimeInterval) {
        guard let commercialId = marker.id else { return }

        let mode = MarkerSkipMode.current(for: "commercial")
        guard mode != .off else { return }
        let autoSkipAds = mode == .automatic

        // Only auto-skip when actually inside the marker (not during preview window)
        let insideMarker = currentTime >= marker.startTimeSeconds

        // Auto-skip with a visible countdown when the setting is on.
        if autoSkipAds && !skippedCommercialIds.contains(commercialId) && insideMarker && !userDeclinedAutoSkip {
            if activeMarker == nil {
                activeMarker = marker
                showSkipButton = true
            }
            if skipCountdownTimer == nil && skipCountdownSeconds == 0 {
                startSkipCountdown(for: marker)
            }
            return
        }

        // Show skip button if not already skipped
        if !skippedCommercialIds.contains(commercialId) && activeMarker == nil {
            activeMarker = marker
            showSkipButton = true
        }
    }

    /// The pill is up: a marker is active, or Up Next is folded into it.
    var showsSkipPill: Bool { showSkipButton || upNextCollapsed }

    /// Skip to end of current marker (called from UI skip button)
    func skipActiveMarker() async {
        guard let marker = activeMarker else { return }
        await skipMarker(marker)
    }

    /// Skip to end of a specific marker
    private func skipMarker(_ marker: TitleMarker) async {
        // Stop any running auto-skip countdown — this funnels both the manual
        // skip (user clicked the pill) and the countdown reaching 0.
        cancelSkipCountdownTimer()
        // Mark as skipped to prevent re-showing button if user seeks back
        if marker.isIntro {
            hasSkippedIntro = true
        } else if marker.isCredits, let creditsId = marker.id {
            skippedCreditsIds.insert(creditsId)
        } else if marker.isCommercial, let commercialId = marker.id {
            skippedCommercialIds.insert(commercialId)
        } else if marker.isRecap, let recapId = marker.id {
            skippedRecapIds.insert(recapId)
        }

        // A marker skip leaves the replay window like any absolute seek.
        endReplayWindow()

        switch MarkerSkipPolicy.outcome(
            isCredits: marker.isCredits,
            markerEnd: marker.endTimeSeconds,
            duration: duration
        ) {
        case .finish:
            // Credits run to the file end, so finish instead of seeking: the
            // engine turns a seek into its end epsilon into `.paused` and never
            // sends `.ended`, which would park the player on the last frame.
            activeMarker = nil
            showSkipButton = false
            await finishPlayback()

        case .seek(let target):
            // Intro / recap / ad, or a credits marker that ends mid-stream:
            // ordinary seek, clamped just inside the media.
            // Preserve the chrome state across the skip: if the controls were
            // hidden (the pill owned focus), the jump must NOT pop the rail open;
            // if they were already up, keep them up.
            await seek(to: target, revealsControls: showControls, exact: true)

            // Hide button
            activeMarker = nil
            showSkipButton = false
        }
    }

    /// Label for current skip button
    var skipButtonLabel: String {
        if upNextCollapsed { return remediaAlsoLikeUp == nil ? String(localized: "Up Next") : RemediaAlsoLike.heading }   // Remedia: the pill says what its card says
        guard let marker = activeMarker else { return String(localized: "Skip") }
        if marker.isIntro {
            return String(localized: "Skip Intro")
        } else if marker.isCredits {
            return String(localized: "Skip Credits")
        } else if marker.isCommercial {
            return String(localized: "Skip Ad")
        } else if marker.isRecap {
            return String(localized: "Skip Recap")
        }
        return String(localized: "Skip")
    }

    /// Pill title. The auto-skip countdown is shown as a left-to-right fill
    /// sweep on the pill (SkipPillButton.beginFill, driven by
    /// PlayerContainerViewController from `skipCountdownSeconds`), not as a
    /// "· N" text suffix — so this is always just the base label.
    var skipButtonDisplayLabel: String {
        skipButtonLabel
    }

    /// True when the skip pill is the lone on-screen affordance — chrome
    /// hidden, not scrubbing, no post-video, live video frame — and should
    /// own focus so a single Select jumps forward. Mirrors
    /// `controlsFocusActive`: while true the SwiftUI content layer releases
    /// focus and `PlayerContainerViewController` routes it to the pill.
    var skipPillOwnsFocus: Bool {
        showsSkipPill
            && !skipPillDismissed
            && !showControls
            && !isScrubbing
            && postVideoState == .hidden
            && pausePresentation == .frame
    }

    /// Up Next plays each episode's best file unless the user picked one; then it keeps that tier.
    func upNextVersionChoice() -> VersionChoice {
        guard pickedVersion else { return .best }
        if upNextTier == nil { upNextTier = playingTier }
        return upNextTier.map(VersionChoice.matchingTier) ?? .best
    }

    /// Resolution tier of the version playing, for Up Next.
    private var playingTier: Int {
        switch source {
        case .provider(let playback): VersionRanking.key(playback.stream.source).tier
        }
    }

    // MARK: - Post-Video Handling

    /// Up Next opens at the credits only for the "Up Next" choice; movies and playlists keep their own path.
    private var opensUpNextAtCredits: Bool {
        playQueue != nil || metadata.type != "episode" || CreditsBehavior.current().showsUpNextAtCredits
    }

    /// Resolve the next episode EARLY (as soon as Aether's AVPlayer is
    /// available) so it's ready by the time handlePlaybackEnded() presents the
    /// EpisodeSummaryOverlay, rather than fetching only at end-of-episode. Runs
    /// once per episode; later currentAVPlayer re-emissions are no-ops.
    private func resolveNextEpisodeEarlyIfNeeded() async {
        guard playQueue == nil, metadata.type == "episode" else { return }
        guard !nextEpisodeResolvedEarly else { return }
        nextEpisodeResolvedEarly = true

        guard let next = await fetchNextEpisode() else { return }
        nextEpisode = next
        Task { await loadUpNextEpisodes() }
    }

    /// At the credits boundary (or one countdown from the end): enter the Up Next flow.
    private func triggerPostVideoTransition() {
        Task { await handlePlaybackEnded() }
    }

    /// Remedia: nothing follows this title, so Up Next offers one title of the library he may also like, when the
    /// server has one (`RemediaAlsoLike`). True when the card is up with it. It asks and waits: no countdown is
    /// started. The server is asked once a title; a pick that is held (the card was folded away, or the viewer
    /// went back before the credits) comes back with no second lookup. A film's lookup shows nothing: an item
    /// with no card never publishes `.loading`, for which the page would mount one.
    private func remediaOfferAlsoLike(_ generation: Int) async -> Bool {
        guard !remediaAlsoLikeSpent, playQueue == nil, case .provider(let playback) = source,
              let ended = RemediaAlsoLike.ended(playback.item) else { return false }
        if remediaAlsoLike == nil {
            guard !remediaAlsoLikeAsked else { return false }
            remediaAlsoLikeAsked = true
            // An episode whose season could not be read is not known to be its show's last: it is asked again.
            if playback.item.kind == .episode, await providerUpNext(playback).season.isEmpty {
                if generation == itemGeneration { remediaAlsoLikeAsked = false }
                return false
            }
            guard generation == itemGeneration else { return false }
            remediaAlsoLikeLooking = true
            let (state, time) = (postVideoState, currentTime)
            remediaAlsoLikeSeen.formUnion([ended.ref, playback.item.ref])
            let seen = remediaAlsoLikeSeen
            let finding = Task { await RemediaAlsoLike.load(after: playback.detail, besides: seen, from: playback.provider) }
            let pick = await RemediaAlsoLike.settled(finding, within: remediaAlsoLikePatience)
            // The item changed or the player is closing: nothing here is this lookup's to write.
            guard generation == itemGeneration, !shouldDismiss else { return false }
            let finished = remediaAlsoLikeFinished
            (remediaAlsoLikeLooking, remediaAlsoLikeFinished) = (false, false)
            guard let pick else {
                // The title was finished while the server was asked (its end, or Skip Credits), and nothing
                // came: the player closes, as it did.
                if finished { shouldDismiss = true }
                return false
            }
            remediaAlsoLike = pick
            remediaAlsoLikeSeen.insert(pick.title.ref)
            providerEpisodeItems[pick.plays.ref.itemID] = pick.plays
            // The card was put away, or the viewer went back before the credits, while the server was asked:
            // the pick is held for when the title ends again. A title that was finished meanwhile gets its card.
            guard finished || (postVideoState == state && currentTime >= time - 1) else { return false }
        }
        guard let pick = remediaAlsoLike else { return false }
        nextEpisode = ProviderPlaybackMetadata.listing(item: pick.plays)
        upNextCollapsed = false
        postVideoState = .showingEpisodeSummary
        remediaStartAlsoLikeCountdown()
        // Made ready now, so a failure shows before Play is pressed.
        Task { if let next = nextEpisode { await preparedNextProviderPlayback(for: next) } }
        return true
    }

    /// Remedia: the card counts down `RemediaUpNextWait.alsoLikeCountdown` seconds, in the ring Up Next's countdown uses,
    /// and then goes away for good (`remediaSpendAlsoLike`). The count never starts the pick: that is Play's.
    private func remediaStartAlsoLikeCountdown() {
        countdownSeconds = RemediaUpNextWait.alsoLikeCountdown
        countdownTotalSeconds = countdownSeconds
        isCountdownPaused = false
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.remediaAlsoLikeUp != nil else { return }
                self.countdownSeconds -= 1
                if self.countdownSeconds <= 0 { self.remediaSpendAlsoLike() }
            }
        }
    }

    /// Remedia: the card is put away, by its countdown or by Dismiss or Back, and stays away for this item. A title that is
    /// over closes the player, as for a title nothing follows; one that still plays plays on, with no pill left behind.
    private func remediaSpendAlsoLike() {
        remediaAlsoLikeSpent = true
        let over = remediaIsOver
        dismissPostVideo()
        if over { shouldDismiss = true }
    }

    /// Playback is over for good: the stream reached its end, or a credits skip
    /// consumed everything left. Runs the end-of-playback funnel, then exits the
    /// player when nothing followed it. Do not fold this into
    /// `handlePlaybackEnded()`: its other caller runs mid-credits and must not exit.
    func finishPlayback() async {
        // Remedia: Up Next that the viewer dismissed stays dismissed: the title is over, nothing is offered, the next
        // title does not start, and the player closes, as it does when nothing follows. The card the glance folded by
        // itself still comes back below.
        if upNextCollapsed, remediaUpNextDismissedByViewer { dismissPostVideo(); shouldDismiss = true; return }
        // Remedia: the card that counted down or was put away is gone for this item: the title is over, and the player closes.
        if remediaAlsoLikeSpent { dismissPostVideo(); shouldDismiss = true; return }
        await handlePlaybackEnded()
        // Remedia: a title that is finished while the server is asked what he may also like waits for the answer,
        // which closes the player when nothing comes (`remediaOfferAlsoLike`).
        if remediaAlsoLikeLooking { remediaAlsoLikeFinished = true; return }
        if postVideoState == .hidden {
            shouldDismiss = true
        }
    }

    func handlePlaybackEnded() async {
        let isEpisode = metadata.type == "episode"
        // This funnel ends ONE item, and it awaits twice before it commits any
        // state. A swap landing in either gap would otherwise write the
        // outgoing episode's ending onto the incoming one — mark it watched at
        // ~0s and open Up Next for the episode after it.
        let generation = itemGeneration

        // Don't re-enter if already showing post-video
        guard postVideoState == .hidden else { return }
        // Remedia: a card that counted down or was put away does not come back, not at the credits of a rewatch either.
        guard !remediaAlsoLikeSpent else { return }

        // Movies: no Up Next, just mark watched. A playlist's next entry follows any type.
        guard playQueue != nil || isEpisode else {
            await markCurrentAsWatched()
            // Remedia: a film nothing follows offers one title he may also like, where it offered nothing.
            _ = await remediaOfferAlsoLike(generation)
            return
        }

        // Marked beside the page, so Up Next opens at the credits rather than after
        // the server's replies. A folded Up Next was marked when it first opened.
        if !upNextCollapsed {
            Task {
                guard generation == self.itemGeneration else { return }
                await self.markCurrentAsWatched()
            }
        }
        upNextCollapsed = false
        postVideoState = .loading

        // TV Show: Only show PostVideo if there's a next episode

        // Fetch next episode
        // Already resolved early (or folded Up Next): no second lookup.
        let resolvedNext: TitleMetadata?
        if playQueue == nil, let known = nextEpisode { resolvedNext = known } else { resolvedNext = await fetchNextEpisode() }
        guard generation == itemGeneration else { return }
        nextEpisode = resolvedNext

        // No next episode: Skip PostVideo - just let the video play through
        guard nextEpisode != nil else {
            postVideoState = .hidden
            // Remedia: a show's last episode offers one title he may also like, where it offered nothing. The
            // server is asked with nothing on screen, as for a film.
            _ = await remediaOfferAlsoLike(generation)
            return
        }

        postVideoState = .showingEpisodeSummary

        // Start countdown and preload
        startAutoplayCountdown()
        // The next episode is prepared now, so a failure shows before the countdown fires.
        Task {
            if let next = nextEpisode { await preparedNextProviderPlayback(for: next) }
        }
    }

    /// Load the current season's episode list for the Up Next panel, sorted
    /// by index. When the current episode is the season finale, appends the
    /// next season's opener (via `fetchNextEpisode()`) so the panel still has
    /// an up-next row to show. No-ops (clears to []) for non-episode content
    /// or on any fetch failure.
    func loadUpNextEpisodes() async {
        let generation = itemGeneration
        guard playQueue == nil else { return }
        guard metadata.type == "episode" else {
            upNextEpisodes = []
            return
        }
        if case .provider(let playback) = source {
            let upNext = await providerUpNext(playback)
            guard generation == itemGeneration else { return }
            var episodes = upNext.season
            // Season finale: the next season's opener is the up-next row.
            if let next = upNext.next, next.parentRef != playback.detail.item.parentRef {
                episodes.append(next)
            }
            upNextEpisodes = episodes.map(ProviderPlaybackMetadata.listing(item:))
        }
    }

    /// Load cast for the Insights rail panel from TMDB credits (headshots and
    /// character names), when the item resolves to a TMDB id; [] otherwise.
    func loadInsightsCast() async {
        let generation = itemGeneration
        let isMovie = metadata.type == "movie"
        let tmdbId = await insightsTmdbID()
        guard generation == itemGeneration else { return }

        var people: [MediaPerson] = []

        if let tmdbId {
            if metadata.type == "episode",
               let season = metadata.parentIndex, let episode = metadata.index,
               let episodeCast = await TMDBClient.shared.episodeCastCredits(
                   showTmdbId: tmdbId, season: season, episode: episode) {
                people = InsightsCastMapper.mediaPeople(fromTMDB: episodeCast, titleTmdbId: tmdbId, titleIsMovie: false)
            } else {
                let credits = await TMDBClient.shared.castCredits(tmdbId: tmdbId, type: isMovie ? .movie : .tv)
                people = InsightsCastMapper.mediaPeople(fromTMDB: credits, titleTmdbId: tmdbId, titleIsMovie: isMovie)
            }
        }

        guard generation == itemGeneration else { return }
        insightsCast = people
    }

    /// Load trivia for the Insights panel, with the same tmdb id resolution as
    /// `loadInsightsCast()`. Every failure reads as no trivia.
    func loadInsightsTrivia() async {
        let generation = itemGeneration
        let tmdbId = await insightsTmdbID()
        guard generation == itemGeneration else { return }

        guard let tmdbId else {
            guard generation == itemGeneration else { return }
            insightsTrivia = nil
            suppressedTriviaIDs = []
            return
        }

        let season = metadata.type == "episode" ? metadata.parentIndex : nil
        let episode = metadata.type == "episode" ? metadata.index : nil
        let requestType = (metadata.type == "episode" || metadata.type == "show" || metadata.type == "season")
            ? "tv" : "movie"

        // Resolve the primary result using the 404-vs-error-aware API so we can
        // tell "genuinely uncovered" (safe to trigger generation) apart from a
        // transient network hiccup (never trigger; just retry naturally later).
        var primary: TriviaFetchResult = .unavailable
        switch metadata.type {
        case "episode":
            if let season, let episode {
                primary = await InsightsTriviaClient.shared.episodeTriviaResult(
                    showTmdbId: tmdbId, season: season, episode: episode)
            }
        case "show", "season":
            primary = await InsightsTriviaClient.shared.showTriviaResult(showTmdbId: tmdbId)
        default:
            primary = await InsightsTriviaClient.shared.movieTriviaResult(tmdbId: tmdbId)
        }

        var trivia: TitleTrivia?
        if case .found(let t) = primary, !t.isTombstone {
            trivia = t
        } else {
            // Uncovered (tombstone) or genuinely missing. For episodes, fall
            // back to the show's overall trivia — production/casting facts
            // are still relevant to the viewer even without episode-specific
            // coverage yet.
            if metadata.type == "episode",
               case .found(let showTrivia) = await InsightsTriviaClient.shared.showTriviaResult(showTmdbId: tmdbId),
               !showTrivia.isTombstone {
                trivia = showTrivia
            }
            // Only a genuine 404 warrants asking the pipeline to generate —
            // a tombstone is a definitive "nothing to share" (never
            // re-request it) and a network failure should retry naturally
            // later, never fire a request (Global Constraints).
            if case .notFound = primary {
                triggerGenerationIfNeeded(type: requestType, tmdbId: tmdbId, season: season, episode: episode)
                scheduleInsightsRecheck(type: requestType, tmdbId: tmdbId, season: season, episode: episode)
            }
        }
        let suppressed = await InsightsTriviaClient.shared.suppressedFactIDs()

        guard generation == itemGeneration else { return }
        insightsTrivia = trivia
        suppressedTriviaIDs = suppressed
    }

    /// The TMDB id both Insights sections describe: an episode's SHOW (never the
    /// episode's own ids), else the item.
    private func insightsTmdbID() async -> Int? {
        if let providerEpisode { return await providerShowTmdbID(providerEpisode) }
        return metadata.tmdbId
    }

    /// `.provider` episodes only: the playback, since an episode's own ids are
    /// the episode's and its show's come from the series.
    private var providerEpisode: ProviderPlayback? {
        guard case .provider(let playback) = source, metadata.type == "episode" else { return nil }
        return playback
    }

    /// `.provider` only: the series detail's ids, fetched once per show.
    private var providerShowIDs: (show: MediaItemRef, task: Task<[String: String], Never>)?

    /// A provider episode's show TMDB id: the series' own, else resolved from
    /// its tvdb or imdb id. nil when the episode has no show.
    func providerShowTmdbID(_ playback: ProviderPlayback) async -> Int? {
        guard let show = playback.item.grandparentRef else { return nil }
        let task: Task<[String: String], Never>
        if let cached = providerShowIDs, cached.show == show {
            task = cached.task
        } else {
            let provider = playback.provider
            task = Task { (try? await provider.fullDetail(for: show))?.externalIDs ?? [:] }
            providerShowIDs = (show, task)
        }
        let ids = await task.value
        return await InsightsShowIDResolver.shared.resolve(ShowExternalIDs(
            tmdb: ids["tmdb"].flatMap { Int($0) },
            tvdb: ids["tvdb"].flatMap { Int($0) },
            imdb: ids["imdb"]
        ))
    }

    /// Fire a one-shot generation request to the pipeline for a title/episode
    /// that returned a genuine 404. Deduped per item-key for the life of this
    /// view model (session) — never re-fires for the same key even across
    /// multiple `loadInsightsTrivia()` calls (e.g. re-entering the panel).
    private func triggerGenerationIfNeeded(type: String, tmdbId: Int, season: Int?, episode: Int?) {
        let key = season != nil && episode != nil
            ? "tv:\(tmdbId):S\(season!)E\(episode!)"
            : "\(type == "movie" ? "movie" : "tv"):\(tmdbId)"
        guard !requestedInsightKeys.contains(key) else { return }
        requestedInsightKeys.insert(key)
        // For an episode the generation title must be the SHOW title, not the
        // episode name (the pipeline searches Wikipedia/Fandom by show). Use
        // grandparentTitle for episodes; fall back to the item title otherwise.
        let requestTitle = (metadata.type == "episode"
            ? (metadata.grandparentTitle ?? metadata.title)
            : metadata.title) ?? ""
        let req = InsightsGenerationRequest(
            type: type == "movie" ? "movie" : "tv", tmdbId: tmdbId,
            season: season, episode: episode,
            title: requestTitle, year: metadata.year)
        Task { await InsightsTriviaClient.shared.requestGeneration(req) }
    }

    /// Back-off for the mid-playback trivia re-check: a quick first probe, then
    /// every ~2 min out to ~20 min, since a cold title can take 10 to 15 min to generate.
    private static let insightsRecheckDelays: [Int] = [20] + Array(repeating: 120, count: 10)

    private func scheduleInsightsRecheck(type: String, tmdbId: Int, season: Int?, episode: Int?) {
        insightsRecheckTask?.cancel()
        let generation = itemGeneration
        insightsRecheckTask = Task { [weak self] in
            for delay in Self.insightsRecheckDelays {
                try? await Task.sleep(for: .seconds(delay))
                guard let self, !Task.isCancelled, self.itemGeneration == generation else { return }
                let result: TriviaFetchResult
                if let season, let episode {
                    result = await InsightsTriviaClient.shared.episodeTriviaResult(
                        showTmdbId: tmdbId, season: season, episode: episode)
                } else if type == "tv" {
                    result = await InsightsTriviaClient.shared.showTriviaResult(showTmdbId: tmdbId)
                } else {
                    result = await InsightsTriviaClient.shared.movieTriviaResult(tmdbId: tmdbId)
                }
                if case .found(let t) = result {
                    await MainActor.run {
                        guard self.itemGeneration == generation else { return }
                        if !t.isTombstone { self.insightsTrivia = t }
                    }
                    return // covered or tombstone: done either way
                }
            }
        }
    }

    /// `.provider` half of the next-episode lookup: the current season's
    /// episodes in order, and the episode after the current one. Every item
    /// returned is registered so its shim maps back to it.
    private func providerUpNext(_ playback: ProviderPlayback) async -> (season: [MediaItem], next: MediaItem?) {
        let generation = itemGeneration
        let task: Task<(season: [MediaItem], next: MediaItem?), Never>
        if let fetch = providerUpNextFetch, fetch.generation == generation {
            task = fetch.task
        } else {
            task = Task { await EpisodePicker.upNext(after: playback.detail.item, provider: playback.provider) }
            providerUpNextFetch = (generation, task)
        }
        let result = await task.value
        if result.season.isEmpty, providerUpNextFetch?.generation == generation {
            providerUpNextFetch = nil
        }
        for item in result.season + [result.next].compactMap({ $0 }) {
            providerEpisodeItems[item.ref.itemID] = item
        }
        return result
    }

    /// A playlist row's still: an episode's frame, otherwise the backdrop.
    static func queueThumbnailURL(for item: MediaItem) -> URL? {
        item.kind == .episode ? item.artwork.thumbnail ?? item.artwork.backdrop
            : item.artwork.backdrop ?? item.artwork.thumbnail
    }

    /// Up Next thumbnail for an episode's shim, from its own artwork.
    func providerThumbnailURL(for episode: TitleMetadata) -> URL? {
        // A playlist entry is a listing shell: its art is the item's.
        if let key = episode.ratingKey,
           let item = playQueue?.entries.first(where: { $0.item.ref.itemID == key })?.item {
            // Remedia: an episode held back shows the series' wide picture (`RemediaSpoilerSafe`).
            if RemediaSpoilerSafe.conceals(item, revealed: []) { return RemediaSpoilerSafe.art(of: item) }
            return Self.queueThumbnailURL(for: item)
        }
        guard let key = episode.ratingKey, let item = providerEpisodeItems[key] else { return nil }
        if RemediaSpoilerSafe.conceals(item, revealed: []) { return RemediaSpoilerSafe.art(of: item) }   // Remedia: as above
        // Remedia: a film he may also like shows its wide picture, as a list's film does.
        if remediaAlsoLike?.plays.ref == item.ref { return Self.queueThumbnailURL(for: item) }
        return item.artwork.thumbnail ?? item.artwork.backdrop
    }

    /// Fetch the next episode for TV shows
    func fetchNextEpisode() async -> TitleMetadata? {
        // A playlist plays its next entry, any type. No side effects: the swap advances.
        if let playQueue {
            return playQueue.next.map { ProviderPlaybackMetadata.listing(item: $0.item) }
        }
        switch source {
        case .provider(let playback):
            return await providerUpNext(playback).next.map(ProviderPlaybackMetadata.listing(item:))
        }
    }

    /// Start autoplay countdown timer
    /// The Countdown setting in seconds: 5 when unset, 0 when off.
    private var autoplayCountdownSetting: Int {
        UserDefaults.standard.object(forKey: "autoplayCountdown") == nil
            ? AutoplayCountdown.fiveSeconds.rawValue
            : UserDefaults.standard.integer(forKey: "autoplayCountdown")
    }

    func startAutoplayCountdown() {
        let countdownSetting = autoplayCountdownSetting

        // 0 means disabled
        guard countdownSetting > 0 else {
            return
        }
        // Autoplay Limit: past it, Up Next waits for the remote.
        guard AutoplayLimit.current.allowsAutoplay(afterEpisodesInARow: episodesInARow) else { return }
        guard !RemediaCollectionQueue.asks(playQueue), remediaAlsoLikeUp == nil else { return }   // Remedia: after a film of its collection, and for a title he may also like, Up Next asks and waits for the remote

        countdownSeconds = countdownSetting
        // The ring draws remaining/total, so it needs the RESOLVED setting.
        // Re-reading the raw default at the ring is what broke it:
        // `integer(forKey:)` answers 0 for a key nobody has written, and
        // nothing writes this one until the user visits the picker — so on a
        // default install the arc trimmed to zero and never moved.
        countdownTotalSeconds = countdownSetting
        isCountdownPaused = false

        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                guard !self.isCountdownPaused else { return }

                self.countdownSeconds -= 1

                if self.countdownSeconds <= 0 {
                    self.countdownTimer?.invalidate()
                    await self.playNextEpisode(autoplayed: true)
                }
            }
        }
    }

    /// Clear preloaded data
    private func clearPreloadedData() {
        nextProviderPrepare = nil
        nextEpisodeError = nil
    }

    /// `.provider` only: the next episode's playback. One prepare per target,
    /// shared by the countdown start and the swap; a failure is shown and
    /// forgotten, so Play Now asks again.
    @discardableResult
    private func preparedNextProviderPlayback(for next: TitleMetadata) async -> ProviderPlayback? {
        guard case .provider(let playback) = source else { return nil }
        let generation = itemGeneration
        let key = next.ratingKey ?? ""
        let task: Task<ProviderPlayback?, Never>
        if let pending = nextProviderPrepare, pending.key == key {
            task = pending.task
        } else if let item = providerEpisodeItems[key] {
            let provider = playback.provider
            let version = upNextVersionChoice()
            let quality = sessionQuality
            let throughput = lastThroughput
            task = Task {
                do {
                    return try await ProviderPlayback.prepare(item: item, provider: provider, version: version,
                                                              quality: quality, throughput: throughput,
                                                              awaitingExtras: false)
                } catch {
                    print("🎬 [PostVideo] Next provider episode failed to prepare: \(error)")
                    return nil
                }
            }
            nextProviderPrepare = (key, task)
        } else {
            showNextEpisodeError()
            return nil
        }
        let prepared = await task.value
        guard generation == itemGeneration else { return nil }
        if prepared == nil {
            if nextProviderPrepare?.key == key { nextProviderPrepare = nil }
            showNextEpisodeError()
        }
        return prepared
    }

    /// Stops the countdown and says why. The post-video page shows it; with
    /// no page up (a pick from the Up Next panel) it shows as a notice.
    private func showNextEpisodeError() {
        let message = playQueue == nil ? String(localized: "Couldn't load the next episode.") : String(localized: "Couldn't load the next item.")
        nextEpisodeError = message
        if remediaAlsoLikeUp == nil { cancelCountdown() }   // Remedia: the card of a title he may also like counts down to its own end, whatever
        if postVideoState == .hidden { showCompatibilityNotice(message) }
    }

    /// Cancel countdown but stay on summary
    func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        isCountdownPaused = true
    }

    /// Play a specific episode from the Up Next panel. Reuses the full
    /// playNextEpisode() reset path (filmstrip/replay/marker/generation reset)
    /// by substituting the target as the resolved next episode. Note this
    /// still marks the CURRENT episode watched — same semantics as advancing
    /// normally, even when jumping ahead or back within the season.
    func playEpisode(_ episode: TitleMetadata) async {
        // A playlist pick goes by position, through `playQueueEntry(at:)`.
        guard playQueue == nil, episode.ratingKey != metadata.ratingKey else { return }
        nextEpisode = episode
        await playNextEpisode()
    }

    /// Plays the playlist entry at `index`, by position, so a repeated title still plays.
    func playQueueEntry(at index: Int) async {
        guard let playQueue, playQueue.entries.indices.contains(index), index != playQueue.index else { return }
        nextEpisode = ProviderPlaybackMetadata.listing(item: playQueue.entries[index].item)
        await playNextEpisode(queueIndex: index)
    }

    /// Play the next episode. `autoplayed` is the countdown running out; any
    /// other start comes from the remote and begins a new run.
    /// `queueIndex` is a playlist jump; nil moves a playlist on by one.
    func playNextEpisode(autoplayed: Bool = false, queueIndex: Int? = nil) async {
        guard let next = nextEpisode else { return }
        // A swap awaits its provider first, so a second call (the
        // countdown and a Play Now press) must not start another one.
        guard !isSwappingItem else { return }

        // Everything below runs while the OUTGOING episode is still playing.
        // See `isSwappingItem`.
        isSwappingItem = true
        defer { isSwappingItem = false }

        // The next episode's stream comes before anything is torn down: if
        // the provider can't serve it, the current episode plays on.
        nextEpisodeError = nil
        let stops = stopCount
        guard let nextProviderPlayback = await preparedNextProviderPlayback(for: next) else { return }
        // The player was closed while the provider answered.
        guard stops == stopCount else { return }

        // A step-down or track reload for the outgoing episode must not land on the next one.
        streamWorkTask?.cancel()
        longStallTask?.cancel()
        longStallTask = nil

        // A playlist pick before the credits leaves the item resumable: stopped at the playhead, not watched.
        let reachedEnd = queueIndex == nil || hasTriggeredPostVideo || postVideoState != .hidden
        if reachedEnd {
            await markCurrentAsWatched()
        }
        // The outgoing item's play session ends here.
        await stopProviderReporter(at: currentTime)
        // Remedia: that stop is the item's resume point again on a Jellyfin server, though it was marked watched
        // a few lines up. So an item that reached its end is marked once more, after the stop.
        if reachedEnd, case .provider(let ended) = source { try? await ended.provider.markPlayed(ended.item.ref) }
        // Remedia: the player was told to close while this waited (Dismiss on Up Next over a title that is over).
        // The next title is not started in a player that is closing.
        guard !shouldDismiss else { return }

        // Stop countdown and reset all countdown state
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownSeconds = 0
        isCountdownPaused = false
        episodesInARow = autoplayed ? episodesInARow + 1 : 1

        upNextCollapsed = false
        postVideoState = .hidden

        // Source, display shim and reporter move together; the outgoing
        // reporter was stopped above.
        metadata = ProviderPlaybackMetadata.make(
            detail: nextProviderPlayback.detail,
            source: nextProviderPlayback.stream.source,
            extras: nextProviderPlayback.extras
        )
        setProviderStream(nextProviderPlayback)
        duration = Self.metadataDuration(metadata)
        // metadata isn't @Published (its ratingKey is the only identity
        // signal), so bump this explicitly for anything that caches
        // per-item state and needs to reset across the swap.
        itemGeneration += 1
        // An Off picked on the last title does not carry over.
        subtitlesPickedOff = false
        if let queueIndex { playQueue?.jump(to: queueIndex) } else { playQueue?.advance() }
        providerTargetSourceID = nil
        // Work queued for the outgoing item never runs, so nothing else clears this.
        trackReloadQueued = false
        // Nothing has played on the new item yet, so nothing can have ended.
        currentItemHasStarted = false
        // Clear stale Up Next rows from the outgoing episode's season; the
        // resolve-early hook repopulates them for the new episode.
        upNextEpisodes = []
        // Clear the outgoing item's cast; the container's $itemGeneration
        // sink reloads it for the new episode.
        insightsCast = []
        // Same for trivia — the container's $itemGeneration sink reloads
        // it for the new episode via loadInsightsTrivia().
        insightsTrivia = nil
        suppressedTriviaIDs = []
        // Cancel any in-flight re-check for the outgoing item; loadInsightsTrivia()
        // schedules a fresh one for the new item if needed.
        insightsRecheckTask?.cancel()
        insightsRecheckTask = nil
        // Release the outgoing episode's scrub pictures. Without this a binge
        // retains every episode's trickplay frames.
        releaseThumbnailCache()

        // Re-resolve the title logo for the new episode.
        fetchTitleLogoIfNeeded()

        // A series episode starts at 0; a playlist entry at its own resume point.
        startOffset = playQueue == nil || !metadata.isInProgress ? nil : metadata.viewOffset.map { TimeInterval($0) / 1000 }

        // Reset skip tracking for new episode — but keep hasTriggeredPostVideo = true
        // until after startPlayback() completes. The old time observer can emit stale
        // time values (from the previous episode's position) during the async transition.
        // If hasTriggeredPostVideo were false, checkMarkers could immediately re-trigger
        // post-video using the stale time against the new episode's credits markers.
        hasSkippedIntro = false
        skippedCreditsIds.removeAll()
        skippedCommercialIds.removeAll()
        skippedRecapIds.removeAll()
        // checkMarkers pauses under the Up Next card, so the outgoing credits marker
        // would keep the pill on the new episode and skip its credits on a press.
        activeMarker = nil
        showSkipButton = false

        // Clear any replay window left open from the previous episode — its
        // invokedAt is a timestamp on episode N's timeline, meaningless (and
        // dangerously coincidental) on episode N+1's, and would otherwise
        // silently revert subtitles mid-scene with no relationship to any
        // action the user took in the new episode.
        clearReplayWindow()

        // Reset auto-skip countdown state
        cancelSkipCountdownTimer()
        userDeclinedAutoSkip = false
        nextEpisode = nil
        // Remedia: the pick was the outgoing title's. The title that starts is asked for its own.
        remediaAlsoLike = nil
        (remediaAlsoLikeAsked, remediaAlsoLikeLooking, remediaAlsoLikeFinished, remediaAlsoLikeSpent) = (false, false, false, false)
        chapterThumbnails = [:]

        // New episode: allow the early next-episode resolve to run again.
        nextEpisodeResolvedEarly = false
        upNextEpisodesLoaded = false

        // New metadata requires a fresh route/URL plan.
        resetPreparedStreamContext()
        await ensureStreamURLPrepared()

        // Clear preloaded data
        clearPreloadedData()

        // The track intent resolves again on the new item.
        hasAppliedAudioPreference = false
        hasAppliedSubtitlePreference = false
        audioTracks = []
        subtitleTracks = []

        // The swap reuses this AetherPlayer, so the engine replaces the item on
        // a layer that is already on screen. Without this the outgoing item is
        // detached before the incoming one is ready and the viewer sees a black
        // frame between episodes. The request is consumed by the load inside
        // startPlayback().
        aetherPlayer?.prepareForItemReplacement()

        // Start playback — new time observer starts with time ≈ 0 after this returns
        await startPlayback()

        // Safe to allow post-video detection now: the old time observer has been
        // replaced and time values reflect the new episode's actual position.
        hasTriggeredPostVideo = false
        // Arm the end funnel here: stale events from the outgoing episode are
        // already dropped, and a `.playing` lost in the swap window would leave it off.
        // Remedia: not after a start that failed. Nothing has played, and the clock may still be the last episode's.
        if !playbackState.isFailed { currentItemHasStarted = true }
    }

    /// Dismiss post-video overlay and return to fullscreen video
    /// Note: Does NOT reset hasTriggeredPostVideo - that prevents re-triggering while still in the credits.
    /// The flag is only reset when seeking backwards past the trigger point or starting new content.
    func dismissPostVideo() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        upNextCollapsed = false
        postVideoState = .hidden
        nextEpisode = nil
        countdownSeconds = 0
        isCountdownPaused = false
        // Don't reset hasTriggeredPostVideo here - prevents immediate re-trigger
        clearPreloadedData()
    }

    /// Back or Dismiss on Up Next. With a next episode the page folds into the pill and the
    /// credits play on; the next episode and its preload stay. Otherwise it closes.
    func closePostVideo(byViewer: Bool = true) {
        // Remedia: Up Next is dismissed over a title that is over: the player closes, where its button stood on the
        // last frame with nothing to come. A hand-over to the next title that is under way stops (`playNextEpisode`).
        // Over is also a title paused within a second of its end (`remediaIsOver`).
        // Remedia: the card of a title he may also like is put away for good, however it was put away: no pill.
        if remediaAlsoLikeUp != nil { remediaSpendAlsoLike(); return }
        if remediaIsOver { dismissPostVideo(); shouldDismiss = true; return }
        guard postVideoState == .showingEpisodeSummary, nextEpisode != nil else {
            dismissPostVideo()
            return
        }
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownSeconds = 0
        isCountdownPaused = false
        cancelSkipCountdownTimer()
        // Before the state: the container reads it when the page leaves.
        remediaUpNextDismissedByViewer = byViewer   // Remedia
        upNextCollapsed = true
        postVideoState = .hidden
    }

    /// The Up Next pill: the page comes back, with no countdown (the viewer asked for it).
    func reopenUpNext() {
        guard upNextCollapsed, nextEpisode != nil else { return }
        upNextCollapsed = false
        postVideoState = .showingEpisodeSummary
    }

    // MARK: - Navigation

    /// Navigate to the current episode's season
    func navigateToSeason() {
        guard let seasonKey = metadata.parentRatingKey else { return }
        stopPlayback()
        dismissPostVideo()
        NotificationCenter.default.post(
            name: .navigateToContent,
            object: nil,
            userInfo: ["ratingKey": seasonKey, "type": "season"]
        )
    }

    /// Navigate to the current episode's show
    func navigateToShow() {
        guard let showKey = metadata.grandparentRatingKey else { return }
        stopPlayback()
        dismissPostVideo()
        NotificationCenter.default.post(
            name: .navigateToContent,
            object: nil,
            userInfo: ["ratingKey": showKey, "type": "show"]
        )
    }

    // MARK: - Progress Tracking

    /// Periodic progress, throttled to `reportingInterval` unless `force`.
    func reportPlaybackProgress(time: TimeInterval, force: Bool) {
        // Report every 10 seconds
        guard force || abs(time - lastReportedTime) >= reportingInterval else { return }
        lastReportedTime = time
        guard providerReporterStarted, let reporter = providerReporter else { return }
        enqueueProviderReport { await reporter.progress(position: time) }
    }

    /// Report a playback state change immediately.
    func reportPlaybackState(_ newState: UniversalPlaybackState) {
        reportProviderState(newState)
    }

    /// Final report when the player goes away: stopped, watched past 90%,
    /// then a refresh so the surfaces repaint.
    func reportFinalProgress() async {
        await reportFinalProgress(time: currentTime, duration: duration)
    }

    func reportFinalProgress(time: TimeInterval, duration: TimeInterval) async {
        if case .provider(let playback) = source {
            // Remedia: until this item has played, the clock is not its own. It reads 0, or the
            // item before's while Up Next swaps this one in, when a "playing" may be the old item's too.
            let time = currentItemHasStarted || (providerReporterStarted && !isSwappingItem) ? time : startOffset ?? 0
            await stopProviderReporter(at: time)
            // Remedia: a Jellyfin server keeps the position of that stop as the resume point, on a title marked
            // watched too, and marks one watched by itself only past 90%. So a title left at or after the point
            // it was marked watched at (its credits) is marked once more, after the stop, which clears the position.
            let leftWatched = remediaWatchedAt.map { $0.item == playback.item.ref && time >= $0.time } ?? false
            if duration > 0 && (time / duration > 0.9 || leftWatched) {
                try? await playback.provider.markPlayed(playback.item.ref)
            }
            NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        }
    }

    private func reportProviderState(_ newState: UniversalPlaybackState) {
        guard let reporter = providerReporter else { return }
        let position = currentTime
        switch newState {
        case .playing:
            if providerReporterStarted {
                enqueueProviderReport { await reporter.progress(position: position) }
            } else {
                providerReporterStarted = true
                enqueueProviderReport { await reporter.start(position: position) }
            }
        case .paused:
            guard providerReporterStarted else { return }
            enqueueProviderReport { await reporter.paused(at: position) }
        case .ended:
            Task { await self.stopProviderReporter(at: position) }
        default:
            break
        }
    }

    /// Send `stopped` once for the current play session, even if it never
    /// started: the provider ends its encoding on it.
    private func stopProviderReporter(at position: TimeInterval) async {
        guard let reporter = providerReporter else {
            await providerReportTail?.value
            return
        }
        // Remedia: a session that never played, on a clock that never ran, stops where it would
        // have started. The server keeps a stop's position as the resume point (`ProviderReportLedger.stop`).
        let position = providerReporterStarted || position > 0 ? position : startOffset ?? 0
        providerReporter = nil
        providerReporterStarted = false
        await enqueueProviderReport { await reporter.stopped(at: position) }.value
    }

    @discardableResult
    private func enqueueProviderReport(_ report: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
        let previous = providerReportTail
        let task = Task {
            await previous?.value
            await report()
        }
        providerReportTail = task
        return task
    }

    /// Mark current content as watched (for use before transitioning to next episode)
    func markCurrentAsWatched() async {
        // A provider session stays open: this runs at the credits while the
        // video keeps playing, and `stopped` would end the server session
        // (and a transcode) under it. `.ended`, exit and the swap stop it.
        if case .provider(let playback) = source {
            // Remedia: where the title was first marked, for the stop that follows (`reportFinalProgress`).
            if remediaWatchedAt?.item != playback.item.ref { remediaWatchedAt = (playback.item.ref, currentTime) }
            try? await playback.provider.markPlayed(playback.item.ref)
            NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        }
    }

    // MARK: - Cleanup

    // Isolated: it stops the main actor's timers and observers.
    isolated deinit {
        // Clean up AVPlayer time observer (must happen synchronously in deinit)
        if let timeObserver = _timeObserverForCleanup, let player = _playerForCleanup {
            player.removeTimeObserver(timeObserver)
        }

        controlsTimer?.invalidate()
        scrubTimer?.invalidate()
        wheelScrubbingTimer?.invalidate()
        countdownTimer?.invalidate()
        seekIndicatorTimer?.invalidate()
        skipCountdownTimer?.invalidate()
        aetherStallWatchdogTask?.cancel()
        insightsRecheckTask?.cancel()
        if let observer = appBackgroundObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = appBecameActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = appResignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = itemDidPlayToEndObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        // Ensure screensaver is re-enabled when player is deallocated
        Task { @MainActor in
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }
}

// MARK: - Navigation Notifications

extension Notification.Name {
    /// Posted when player requests navigation to a specific content item
    /// userInfo contains: "ratingKey" (String), "type" (String: "show", "season", "movie")
    static let navigateToContent = Notification.Name("navigateToContent")

    /// Posted when video playback starts (pauses hub polling)
    static let playbackStarted = Notification.Name("playbackStarted")

    /// Posted when video playback stops (resumes hub polling)
    static let playbackStopped = Notification.Name("playbackStopped")
}

/// Resumes a readiness wait once, whichever of the status change and the timeout comes first, and
/// then lets the observation and the timeout go.
nonisolated private final class ReadyWait: @unchecked Sendable {   // every field is read and written under `lock`
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?
    private var observation: NSKeyValueObservation?
    private var timeout: Task<Void, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }

    func hold(_ observation: NSKeyValueObservation, _ timeout: Task<Void, Never>) {
        let over = lock.withLock {
            self.observation = observation
            self.timeout = timeout
            return continuation == nil
        }
        if over { release() }
    }

    func resume(_ value: Bool) {
        let waiting = lock.withLock {
            defer { continuation = nil }
            return continuation
        }
        guard let waiting else { return }
        release()
        waiting.resume(returning: value)
    }

    private func release() {
        // Let both go: the observation's callback holds this wait, so keeping it would leak the pair.
        let (observation, timeout) = lock.withLock {
            defer { self.observation = nil; self.timeout = nil }
            return (self.observation, self.timeout)
        }
        observation?.invalidate()
        timeout?.cancel()
    }
}
