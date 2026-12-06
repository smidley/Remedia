// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2026 Bain Gurley

import Combine
import UIKit

/// A Live TV channel on the visionOS player; switches channel in place. Tuning, the session
/// closer and the refusal messages are `VisionLiveTuner`. Copied from the Mac's live session.
@MainActor
final class VisionLivePlayback: ObservableObject, VisionPlaybackSession, VisionTrackSession {
    let player = AetherPlayer()
    @Published private(set) var channel: UnifiedChannel
    /// Shown instead of the engine's failure: a refused tune or a busy tuner.
    @Published private(set) var notice: String?
    var onFinished: (() -> Void)?

    private let store = LiveTVDataStore.shared
    private let tuner = VisionLiveTuner()
    private var loadTask: Task<Void, Never>?
    private var rolloverTask: Task<Void, Never>?
    private var shownProgramId: String?
    /// Stacked skips land as one seek once they settle; a seek per tap takes a live item down.
    private let windowSeeker = LiveWindowSeekController()

    /// Counted as a Live TV screen while it lives, so the guide is kept fresh behind it.
    private var counted = true

    init(channel: UnifiedChannel) {
        self.channel = channel
        store.remediaLiveScreen(true)
        let player = player
        windowSeeker.attach(LiveWindowSeekController.Player(
            window: { [weak player] in
                guard let window = player?.liveWindow, let range = window.seekableRange else { return nil }
                return LiveSeekableWindow(lowerBound: range.lowerBound, upperBound: window.edgeTime)
            },
            position: { [weak player] in player?.liveWindow.playhead ?? 0 },
            seek: { [weak player] in await player?.seekLive(to: $0) },
            seekToLiveEdge: { [weak player] in await player?.seekToLiveEdge() },
            play: { [weak player] in player?.play() },
            isUserPaused: { [weak player] in player?.state == .paused }
        ))
        windowSeeker.onChange = { [weak self] in self?.objectWillChange.send() }
    }

    var changes: AnyPublisher<Void, Never> { objectWillChange.map { _ in () }.eraseToAnyPublisher() }

    var programme: UnifiedProgram? { store.getCurrentProgram(for: channel) }
    var liveChannel: UnifiedChannel? { channel }

    /// A channel plays the stream it is tuned to through the engine, and has no end.
    var route: VisionPlaybackRoute { .aether }
    var endCard: VisionEndCard? { nil }

    func bind(surface: UIView) { player.bind(surface: surface) }
    func unbind(surface: UIView) { player.unbind(surface: surface) }
    func pause() { player.pause() }
    func play() { player.play() }
    func togglePlayPause() { player.togglePlayPause() }

    /// The channel and its programme, live: the card draws no scrubber.
    var nowPlaying: VisionNowPlaying.State? {
        VisionNowPlaying.State(item: VisionNowPlaying.item(channel: channel, programme: programme),
                               elapsed: 0, duration: 0, isPlaying: player.state == .playing)
    }

    /// Play and pause, a channel switch and a programme's rollover (both through `objectWillChange`).
    var nowPlayingChanges: AnyPublisher<Void, Never> {
        player.$state.map { @Sendable _ in () }.merge(with: objectWillChange.map { @Sendable _ in () }).eraseToAnyPublisher()
    }

    // MARK: - Transport

    /// Where stacked skips will land while they settle, on the session axis.
    var stagedSkipTarget: Double? {
        if case .position(let target) = windowSeeker.pendingRequest { return target }
        return nil
    }

    func skip(by seconds: Double) {
        if player.liveWindow.seekableRange != nil {
            windowSeeker.step(by: seconds)
        } else {
            Task { await player.skip(by: seconds) }
        }
    }

    func goLive() {
        windowSeeker.cancelPending()
        Task { await player.seekToLiveEdge() }
    }

    func seek(to sessionSeconds: Double) {
        windowSeeker.cancelPending()
        Task { await player.seekLive(to: sessionSeconds) }
    }

    // MARK: - Tracks

    var audioChoices: [VisionTrackChoice] { VisionTrackChoice.audio(player.audioTracks.map(VisionPlayback.mediaTrack)) }
    var subtitleChoices: [VisionTrackChoice] { VisionTrackChoice.subtitles(player.subtitleTracks.map(VisionPlayback.mediaTrack)) }
    /// The Delay is kept per channel, under the Apple TV's key.
    var subtitleDelayKey: String { SubtitleDelay.key(forChannel: channel.id) }
    var selectedAudioID: Int? { player.currentAudioTrackId }
    var selectedSubtitleID: Int? { player.currentSubtitleTrackId }
    func selectAudio(_ id: Int) { player.selectAudioTrack(id: id) }
    func selectSubtitle(_ id: Int?) { player.selectSubtitleTrack(id: id) }

    // MARK: - Channels

    /// The channel `offset` places along the whole lineup in its order, wrapping, as the Apple TV
    /// app does; the Guide's filter does not matter. Nil when the lineup has no other.
    func neighbour(_ offset: Int) -> UnifiedChannel? {
        VisionLiveLineup.neighbour(of: channel, offset: offset, in: store.channels)
    }

    func zapChannel(by offset: Int) {
        if let next = neighbour(offset) { switchChannel(to: next) }
    }

    func switchChannel(to newChannel: UnifiedChannel) {
        guard newChannel.id != channel.id else { return }
        channel = newChannel
        shownProgramId = programme?.id
        retry()
    }

    // MARK: - Lifecycle

    func begin() async {
        startRollover()
        retry()
        await loadTask?.value
    }

    func end() {
        if counted {
            counted = false
            store.remediaLiveScreen(false)
        }
        windowSeeker.reset()
        loadTask?.cancel()
        rolloverTask?.cancel()
        tuner.stop()
        player.stop()
    }

    func retry() {
        loadTask?.cancel()
        loadTask = Task { await load() }
    }

    private func load() async {
        notice = nil
        loadSubtitleDelay()
        windowSeeker.cancelPending()
        let channel = channel
        guard let stream = await tuner.tune(channel) else {
            if !Task.isCancelled { notice = tuner.notice }
            return
        }
        do {
            try await player.loadLive(url: stream.url, headers: stream.headers)
        } catch {
            guard !Task.isCancelled, !isCancellationError(error) else { return }
            await tuner.loadFailed(stream, channel: channel)
            if !Task.isCancelled { notice = tuner.notice }
        }
    }

    /// The header follows the programme across its boundaries.
    private func startRollover() {
        shownProgramId = programme?.id
        rolloverTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard let self else { return }
                let id = self.programme?.id
                if id != self.shownProgramId {
                    self.shownProgramId = id
                    self.objectWillChange.send()
                }
            }
        }
    }
}

/// Tunes a channel: the stream URL, headers, the `LiveSessionCloser` and the messages shown for
/// a refused tune. Copied from the Mac's tuner. No engine types, so the player feeds `Stream` to
/// its `loadLive` and shows `notice` as the failure.
@MainActor
final class VisionLiveTuner: ObservableObject {
    struct Stream {
        let url: URL
        let headers: [String: String]
    }

    @Published private(set) var notice: String?
    private let store = LiveTVDataStore.shared
    private let keepalive = LiveSessionCloser()
    private var watchTask: Task<Void, Never>?

    func tune(_ channel: UnifiedChannel) async -> Stream? {
        notice = nil
        keepalive.stop()
        watchTask?.cancel()
        watchTask = store.beganWatching(channel)
        let url: URL
        do {
            guard let resolved = try await store.resolveStreamURL(for: channel) else {
                notice = String(localized: "This channel has no stream.")
                return nil
            }
            url = resolved
        } catch {
            guard !isCancellationError(error) else { return nil }
            notice = (error as? TvheadendError)?.errorDescription ?? String(localized: "Couldn't tune this channel.")
            return nil
        }
        // A tune that finished after Close or a switch still holds the tuner.
        guard !Task.isCancelled else { LiveSessionCloser.release(url); return nil }
        // Closed on the server that opened it once the player is done.
        keepalive.start(url: url, sourceID: channel.sourceId)
        return Stream(url: url, headers: LiveTVClientIdentity.streamHeaders(for: channel))
    }

    /// Call when the engine could not load `stream`.
    func loadFailed(_ stream: Stream, channel: UnifiedChannel) async {
        keepalive.stop()
        if await LiveTunerBusy.sourceIsBusy(stream.url, headers: stream.headers) {
            notice = String(localized: "All tuners are busy. Stop another stream and try again.")
        }
    }

    func stop() {
        watchTask?.cancel()
        keepalive.stop()
    }
}
