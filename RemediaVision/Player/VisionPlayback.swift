// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Combine
import UIKit

/// A title on the visionOS player: timeline reports, skip markers, Up Next and You May Also Like.
/// Owned by `VisionPlaybackController`, so it plays on as the title moves between the window and
/// the cinema. Copied from the Mac session of the same job; the logic is the same line for line,
/// with You May Also Like added at a title's end.
@MainActor
final class VisionPlayback: ObservableObject, VisionTrackSession {
    let player = AetherPlayer()
    @Published private(set) var request: PlaybackRequest
    @Published private(set) var nextEpisode: TitleMetadata?
    @Published private(set) var upNextCountdown: Int?
    @Published private(set) var upNextDismissed = false
    /// Server stream ids picked on a transcode.
    @Published private(set) var chosenAudioID: Int?
    @Published private(set) var chosenSubtitle: SubtitlePick?
    /// A playlist plays through this instead of the show's next episode.
    @Published private(set) var queue: PlayQueue<TitleMetadata>?
    /// The server's reason when it ended this play session (dashboard Stop, paused too long).
    @Published private(set) var serverStopReason: String?
    /// The queue's own word when it is no playlist ("Collection" for a collection's films), set by
    /// the controller from the rows it was handed (`RemediaCollectionQueue.railName`).
    var queueName: String?
    /// The queue's titles as the library lists them, for the queue list's kinds and pictures.
    var queueItems: [MediaItem] = []
    /// After a film of a list Remedia gave it (its collection's films), Up Next asks and waits for
    /// a press (`RemediaCollectionQueue.asks`); set by the controller.
    var upNextAsks = false
    /// The playing episode's season, for the episodes panel; empty for anything else, with a queue,
    /// or when the season cannot be read. A season finale ends with the next season's opener.
    @Published private(set) var seasonEpisodes: [MediaItem] = []
    private var seasonTask: Task<Void, Never>?

    /// The picture over the seek bar while it is dragged.
    private(set) lazy var scrubPicture = VisionScrubPicture { [weak self] seconds in
        await self?.player.still(atSeconds: seconds, maxWidth: 640)
    }

    /// The content filter with no speech source: language muting from the subtitle lines the
    /// engine hands over and from the title's own subtitle file, and an imported list's skips.
    let contentFilter = ContentFilterManager()
    /// What the controls' filter menu says while filtering has no language to work from.
    @Published private(set) var contentFilterNotice: String?
    /// The engine track the filter reads without showing it: subtitles off, no other language source.
    private var silentSubtitleTrackId: Int?
    /// A track just picked to show, until the engine says it shows it (a main-queue turn later):
    /// meanwhile the unseen read must not take the engine's one selection back.
    private var pickedSubtitleID: Int?
    /// The filter silenced the player: with filtering off nothing else is left to undo.
    private var mutedByFilter = false
    /// The engine's lines the filter last had, read again at every tick.
    private var filterCues: [AetherPlayer.SubtitleCue] = []
    /// Reads the words of image lines (PGS, VobSub) ahead of the playhead.
    private lazy var subtitleImageReader: SubtitleImageReader = {
        let reader = SubtitleImageReader()
        reader.onRead = { [weak self] in
            guard let self else { return }
            self.applyFilter(at: self.player.currentTime)
        }
        return reader
    }()

    private let backend: any PlayerBackend
    private var skippedMarkerIDs: Set<String> = []
    private var lastReportBucket = -1
    private var reportedStopped = false
    /// Set by `end()`: a load or reload still in flight must not start playback afterwards.
    private var ended = false
    /// Titles played in a row by the countdown; the Autoplay Limit stops the chain.
    private var episodesInARow = 1
    private var countdownTask: Task<Void, Never>?
    /// Set while the engine stands at the title's end. Published: the end card reads it.
    @Published private(set) var isOver = false
    /// Closes the player once a card that does not count down has waited `endWait` over the end.
    private var endWaitTask: Task<Void, Never>?
    private var nextLookupTask: Task<Void, Never>?
    /// True while the server is asked for the next episode: a title that ends meanwhile waits for it.
    private var lookingUpNext = false
    private var nextTask: Task<Void, Never>?
    private var reloadTask: Task<Void, Never>?
    private var longStallTask: Task<Void, Never>?
    /// Reports "paused" every 10 s while the player is paused.
    private var pausedTimelineTask: Task<Void, Never>?
    private var stallTracker = StallTracker()
    /// Server stream ids a fresh load still has to select on the engine.
    private var pendingEngineAudio: Int?
    private var pendingEngineSubtitle: SubtitlePick?
    private var hasPlayed = false
    /// The title marked watched at its credits, and where they start: a stop at or past that point is
    /// marked again, since the server keeps a stop's position as the resume point on a watched title too.
    private var watchedAt: (id: String, time: TimeInterval)?
    private var didFallBack = false
    /// Subtitles turned off in the player hold for this title, whatever the saved mode.
    private var subtitlesPickedOff = false
    /// A direct-play title still to pick its starting tracks once the engine lists them.
    private var needsStartingTracks = false
    private var cancellables = Set<AnyCancellable>()

    init(request: PlaybackRequest, backend: any PlayerBackend, queue: PlayQueue<TitleMetadata>? = nil) {
        self.request = request
        self.backend = backend
        self.queue = queue
        observePlayer()
    }

    func begin() async {
        lookUpNextEpisode()
        loadSeason()
        await load(startsItem: true)
    }

    /// Set by the controller: the title ended with nothing to play next.
    var onFinished: (() -> Void)?
    /// Set by the controller: plays You May Also Like's pick as a title of its own.
    var onPlayAlsoLike: ((MediaItem) -> Void)?
    /// One title to watch next, for a title that ended with nothing after it.
    @Published private(set) var alsoLike: RemediaAlsoLike.Pick?
    private var alsoLikeTask: Task<Void, Never>?

    var route: VisionPlaybackRoute { VisionPlaybackRoute(plan: request.plan) }

    var endCard: VisionEndCard? {
        VisionEndCard.card(next: nextEpisode, countdown: upNextCountdown, dismissed: upNextDismissed,
                           nearEnd: isNearEnd, alsoLike: alsoLike)
    }

    func bind(surface: UIView) { player.bind(surface: surface) }
    func unbind(surface: UIView) { player.unbind(surface: surface) }
    func pause() { player.pause() }

    // MARK: - Now Playing

    var nowPlaying: VisionNowPlaying.State? {
        let artwork = request.localArtworkURL ?? backend.artworkURL(for: request.item, kind: .poster, width: 600, height: 900)
        return VisionNowPlaying.State(item: VisionNowPlaying.item(request.item, artworkURL: artwork),
                                      elapsed: player.pendingSeekTarget ?? leftAt, duration: runtime,
                                      isPlaying: player.state == .playing)
    }

    /// Transport changes and a new title; the system runs the clock on between them.
    var nowPlayingChanges: AnyPublisher<Void, Never> {
        Publishers.Merge4(player.$state.map { @Sendable _ in () }, player.$duration.map { @Sendable _ in () },
                          player.$pendingSeekTarget.map { @Sendable _ in () }, $request.map { @Sendable _ in () })
            .eraseToAnyPublisher()
    }

    func play() { player.play() }
    func togglePlayPause() { player.togglePlayPause() }
    func skip(by seconds: Double) { Task { await player.skip(by: seconds) } }
    func seekPosition(to seconds: Double) { Task { await player.seek(to: seconds) } }

    func end() {
        ended = true
        cancellables.removeAll()
        countdownTask?.cancel()
        endWaitTask?.cancel()
        nextLookupTask?.cancel()
        seasonTask?.cancel()
        nextTask?.cancel()
        reloadTask?.cancel()
        longStallTask?.cancel()
        pausedTimelineTask?.cancel()
        alsoLikeTask?.cancel()
        scrubPicture.clear()
        contentFilter.reset()
        subtitleImageReader.read([])
        let finish = finishItem(at: leftAt)
        let backend = backend
        let request = request
        // Repaint only after the stopped report and scrobble land.
        Task {
            await finish?.value
            await backend.watchStateDidChange()
        }
        // After the stopped report, so a provider's stop carries the real position.
        Task {
            await finish?.value
            await backend.stopTranscode(request)
        }
        player.stop()
    }

    // MARK: - Loading

    /// `startsItem` picks the title's starting tracks from the server's picks and the saved intents.
    private func load(keepingTransport: Bool = false, startsItem: Bool = false) async {
        hasPlayed = false
        stallTracker.noteSeekOrLoad(at: .now)
        if startsItem {
            loadSubtitleDelay()
            refreshSubtitleSearch()
            contentFilter.beginItem(contentFilterItem())
            silentSubtitleTrackId = nil
            pickedSubtitleID = nil
            player.unseenSubtitleTrackId = nil
            filterCues = []
            subtitleImageReader.read([])
            subtitlesPickedOff = false
            needsStartingTracks = !isTranscoding
            if isTranscoding {
                let start = TrackIntentResolver.startingServerSelection(streams: serverStreams)
                if start.audio != request.selectedServerStreamID(streamType: 2)
                    || start.subtitle != SubtitlePick(request.selectedServerStreamID(streamType: 3)) {
                    await backend.selectStream(start, in: request)
                }
                chosenAudioID = start.audio
                chosenSubtitle = start.subtitle
            }
        }
        // A transcode's text subtitle arrives as a WebVTT rendition nothing selects; the file
        // opens on its default tracks, so picks made on a transcode carry back.
        pendingEngineAudio = isTranscoding ? nil : chosenAudioID
        pendingEngineSubtitle = isTranscoding ? selectedSubtitleID.map(SubtitlePick.track) : chosenSubtitle
        await backend.openPlaySession(request)
        guard !ended else { return }
        try? await player.load(
            url: request.url,
            headers: request.headers,
            startTime: request.startTime,
            externalSubtitles: request.sidecarSubtitles,
            keepingTransport: keepingTransport
        )
        if player.audioIsDropped { fallBackToTranscode() }
    }

    func retry() {
        Task { await player.retry() }
    }

    /// Swaps the stream in place, keeping the title.
    /// `plan` skips the decision. A transcode starts on `streams`, else on the file's playing tracks.
    private func reload(
        quality: StreamingQuality,
        plan: StreamPlan? = nil,
        at time: TimeInterval? = nil,
        streams: TrackPicks? = nil
    ) {
        reloadTask?.cancel()
        longStallTask?.cancel()
        let previous = request
        let time = time ?? player.pendingSeekTarget ?? player.currentTime
        let backend = backend
        // A file that never listed its tracks (a failed start) has no picks to carry.
        let picks = streams ?? (previous.plan == .original && !player.audioTracks.isEmpty ? enginePicksAsServerIDs() : nil)
        reloadTask = Task { [weak self] in
            guard let next = try? await backend.reloadedPlayback(of: previous, quality: quality, plan: plan, at: time, streams: picks),
                  let self, !Task.isCancelled else { return }
            // Same plan from a menu change: only the choice moves.
            if plan == nil, streams == nil, next.plan == previous.plan {
                var kept = previous
                kept.quality = next.quality
                kept.measuredKbps = next.measuredKbps
                kept.measuredAt = next.measuredAt
                request = kept
                return
            }
            if next.plan != .original, let picks {
                await backend.selectStream(picks, in: previous)
                guard !Task.isCancelled else { return }
                if let audio = picks.audio { chosenAudioID = audio }
                if let subtitle = picks.subtitle { chosenSubtitle = subtitle }
            }
            Task { await backend.stopTranscode(previous) }
            guard !ended else { return }
            request = next
            await load(keepingTransport: true)
        }
    }

    /// Auto only: two stalls in a minute, or one that lasts, drops a step.
    private func stallChanged(_ stalled: Bool) {
        longStallTask?.cancel()
        guard stalled, request.quality == .auto else { return }
        switch stallTracker.bufferingStarted(at: .now) {
        case .ignored:
            break
        case .stepDown:
            stepDown()
        case .counted:
            longStallTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(StallTracker.longStall))
                guard !Task.isCancelled else { return }
                self?.stepDown()
            }
        }
    }

    private func stepDown() {
        guard let step = QualityDecision.stepDown(from: request.plan, sourceKbps: request.sourceKbps) else { return }
        stallTracker.noteStepDown()
        print("[Quality] Stalling, stepping down to \(step.label)")
        reload(quality: .auto, plan: .transcode(step))
    }

    /// A direct-play file that never starts gets one retry as a transcode, as on tvOS.
    private func fallBackToTranscode() {
        guard !hasPlayed, !didFallBack, request.plan == .original, !request.isLocal else { return }
        didFallBack = true
        let kbps = request.quality == .auto
            ? QualityDecision.capKbps(setting: .auto, measuredKbps: request.measuredKbps) ?? 8000
            : 8000
        reload(quality: request.quality, plan: .transcode(QualityDecision.highestStep(atMost: kbps)),
               at: request.startTime ?? 0)
    }

    // MARK: - Tracks

    private var isTranscoding: Bool { request.plan != .original }

    /// The Audio panel's tracks, each said in three parts (`RemediaTrackRow`).
    var audioChoices: [VisionTrackChoice] { VisionTrackChoice.audio(mediaAudio) }

    /// The Subtitles panel's tracks, ids as `selectedSubtitleID` reads them.
    var subtitleChoices: [VisionTrackChoice] { VisionTrackChoice.subtitles(mediaSubtitles) }

    /// The Delay is kept per title under the Apple TV's key.
    var subtitleDelayKey: String { SubtitleDelay.key(forRatingKey: request.item.ratingKey) }

    /// The Apple TV's speed set. A title starts at 1x.
    static let speeds: [Float] = [0.5, 1, 1.25, 1.5, 2]

    func setSpeed(_ speed: Float) { player.setRate(speed) }

    /// The tracks the menu and the saved intents read: the server's streams on a transcode,
    /// the engine's joined to them otherwise (ids are the engine's there).
    private var mediaAudio: [MediaTrack] {
        let serverAudio = serverStreams.filter(\.isAudio).map { MediaTrack(from: $0) }
        return isTranscoding ? serverAudio : TrackMerge.mergeAudio(engine: player.audioTracks.map(Self.mediaTrack), server: serverAudio)
    }

    private var mediaSubtitles: [MediaTrack] {
        let serverSubtitles = serverStreams.filter(\.isSubtitle).map { MediaTrack(from: $0) }
        return isTranscoding
            ? serverSubtitles
            : TrackMerge.mergeSubtitles(engine: player.subtitleTracks.map(Self.mediaTrack), server: serverSubtitles)
    }

    static func mediaTrack(_ track: AetherPlayer.Track) -> MediaTrack {
        MediaTrack(id: track.id, name: track.name, language: track.language, languageCode: track.language,
                   codec: track.codec, isDefault: track.isDefault, isForced: track.isForced,
                   isHearingImpaired: track.isHearingImpaired, isCommentary: track.isCommentary,
                   isAudioDescription: track.isAudioDescription, channels: track.channels > 0 ? track.channels : nil,
                   streamIndex: track.isExternal ? nil : track.id, isExternal: track.isExternal)
    }

    var selectedAudioID: Int? {
        isTranscoding ? chosenAudioID ?? request.selectedServerStreamID(streamType: 2) : player.currentAudioTrackId
    }

    var subtitleTracks: [AetherPlayer.Track] {
        isTranscoding ? request.serverTracks(streamType: 3) : player.subtitleTracks
    }

    /// The engine's subtitle selection as the user sees it: the track the filter reads unseen is Off.
    private var shownEngineSubtitleID: Int? {
        let id = player.currentSubtitleTrackId
        if let pickedSubtitleID, id != pickedSubtitleID { return pickedSubtitleID }
        return id != nil && id == silentSubtitleTrackId ? nil : id
    }

    var selectedSubtitleID: Int? {
        guard isTranscoding else { return shownEngineSubtitleID }
        guard let chosenSubtitle else { return request.selectedServerStreamID(streamType: 3) }
        return chosenSubtitle.trackID
    }

    /// On a transcode the server renders the tracks, so a change restarts it at the playhead.
    /// A pick other than what the saved intent resolves to becomes the new intent.
    func selectAudio(_ id: Int) {
        let tracks = mediaAudio
        if let track = tracks.first(where: { $0.id == id }),
           TrackIntentResolver.resolveAudio(intent: TrackIntentStore.effectiveAudioIntent, in: tracks)?.id != id {
            TrackIntentStore.audioIntent = AudioIntent(from: track)
        }
        let subtitle = foreignAudioSubtitle(forAudio: tracks.first { $0.id == id })
        guard isTranscoding else {
            player.selectAudioTrack(id: id)
            if let subtitle {
                pickedSubtitleID = subtitle.trackID
                player.selectSubtitleTrack(id: subtitle.trackID)
            }
            return
        }
        chosenAudioID = id
        if let subtitle { chosenSubtitle = subtitle }
        reload(quality: request.quality, plan: request.plan, streams: TrackPicks(audio: id, subtitle: subtitle))
    }

    /// Foreign Audio follows a new audio language unless subtitles were turned off for this
    /// title: the subtitle to switch to, nil to leave them.
    private func foreignAudioSubtitle(forAudio audio: MediaTrack?) -> SubtitlePick? {
        let intent = TrackIntentStore.effectiveSubtitleIntent
        guard case .foreignAudio = intent, !subtitlesPickedOff, let audio else { return nil }
        return SubtitlePick(TrackIntentResolver.resolveSubtitle(intent: intent, in: mediaSubtitles,
                                                                audioLanguage: audio.languageCode ?? audio.language)?.id)
    }

    func selectSubtitle(_ id: Int?) {
        subtitlesPickedOff = id == nil
        // A pick ends the unseen read: a track picked to show is shown (the one read unseen included),
        // and Off clears the engine, after which the next tick reads a track unseen again.
        silentSubtitleTrackId = nil
        pickedSubtitleID = isTranscoding ? nil : id
        player.unseenSubtitleTrackId = nil
        let audio = mediaAudio.first { $0.id == selectedAudioID }
        TrackIntentStore.subtitleIntent = .afterPick(
            id.flatMap { id in mediaSubtitles.first { $0.id == id } },
            replacing: TrackIntentStore.effectiveSubtitleIntent,
            audioLanguage: audio?.languageCode ?? audio?.language)
        guard isTranscoding else { return player.selectSubtitleTrack(id: id) }
        chosenSubtitle = SubtitlePick(id)
        reload(quality: request.quality, plan: request.plan, streams: TrackPicks(audio: nil, subtitle: SubtitlePick(id)))
    }

    private var serverStreams: [TitleStream] { request.item.Media?.first?.Part?.first?.Stream ?? [] }

    // MARK: - Subtitle search

    /// Whether the Subtitles panel offers a search: the server's rights and providers decide.
    @Published private(set) var subtitleSearchAvailable = false
    private var subtitleSearchTask: Task<Void, Never>?

    private func refreshSubtitleSearch() {
        subtitleSearchTask?.cancel()
        subtitleSearchAvailable = false
        let id = request.id, search = request.subtitleSearch
        subtitleSearchTask = Task { [weak self] in
            let available = await search?.isAvailable() ?? false
            guard let self, !Task.isCancelled, id == request.id else { return }
            subtitleSearchAvailable = available
        }
    }

    func makeSubtitleSearch() -> SubtitleSearchModel? {
        SubtitleSearchModel(
            search: { [weak self] in
                guard let search = self?.request.subtitleSearch else { return [] }
                let language = SubtitleSearchLanguage.alpha2(
                    preferred: TrackIntentStore.effectiveSubtitleIntent.language, device: TrackLanguage.device)
                return try await search.search(language: language)
            },
            install: { [weak self] in await self?.installSubtitle($0) ?? false })
    }

    /// Downloads a result, waits for the server to list it, then reloads at the playhead with it on,
    /// as the Apple TV does.
    private func installSubtitle(_ result: SubtitleSearchResult) async -> Bool {
        let previous = request
        guard let search = previous.subtitleSearch else { return false }
        let known = Set(serverStreams.filter(\.isSubtitle).map(\.id))
        let time = player.pendingSeekTarget ?? player.currentTime
        let audio = isTranscoding ? chosenAudioID : enginePicksAsServerIDs().audio
        do {
            try await search.download(result)
            guard let (next, id) = try await backend.requestWithNewSubtitle(previous, known: known, at: time) else { return false }
            // Up Next swaps the title in place: an answer for the title before must not bring it back.
            func stillHere() -> Bool { !Task.isCancelled && !ended && request.id == previous.id }
            let backend = backend
            guard stillHere() else {
                Task { await backend.stopTranscode(next) }
                return false
            }
            let picks = TrackPicks(audio: audio, subtitle: .track(id))
            if next.plan != .original { await backend.selectStream(picks, in: next) }
            guard stillHere() else {
                Task { await backend.stopTranscode(next) }
                return false
            }
            if let stream = next.item.Media?.first?.Part?.first?.Stream?.first(where: { $0.id == id }) {
                TrackIntentStore.subtitleIntent = .afterPick(
                    MediaTrack(from: stream), replacing: TrackIntentStore.effectiveSubtitleIntent,
                    audioLanguage: mediaAudio.first { $0.id == selectedAudioID }.flatMap { $0.languageCode ?? $0.language })
            }
            reloadTask?.cancel()
            subtitlesPickedOff = false
            if let audio { chosenAudioID = audio }
            chosenSubtitle = .track(id)
            Task { await backend.stopTranscode(previous) }
            request = next
            await load(keepingTransport: true)
            return true
        } catch {
            return false
        }
    }

    /// The engine's playing tracks as server stream ids, joined as `TrackMerge` joins them.
    private func enginePicksAsServerIDs() -> TrackPicks {
        let streams = serverStreams
        let audio = player.currentAudioTrackId.flatMap {
            TrackMerge.serverID(forEngine: $0, engine: player.audioTracks.map(Self.mediaTrack),
                                server: streams.filter(\.isAudio).map { MediaTrack(from: $0) })
        }
        guard let subtitleID = shownEngineSubtitleID else { return TrackPicks(audio: audio, subtitle: .off) }
        let subtitle = TrackMerge.serverID(forEngine: subtitleID, engine: player.subtitleTracks.map(Self.mediaTrack),
                                           server: streams.filter(\.isSubtitle).map { MediaTrack(from: $0) })
        return TrackPicks(audio: audio, subtitle: subtitle.map(SubtitlePick.track))
    }

    /// Selects the pending server picks once the engine lists tracks they can map to.
    private func applyPendingEngineTracks() {
        if needsStartingTracks, !player.audioTracks.isEmpty { pickStartingTracks() }
        let streams = serverStreams
        if let id = pendingEngineAudio, let index = streams.first(where: { $0.id == id })?.index,
           player.audioTracks.contains(where: { $0.id == index }) {
            pendingEngineAudio = nil
            player.selectAudioTrack(id: index)
        }
        guard let pick = pendingEngineSubtitle, !player.subtitleTracks.isEmpty else { return }
        guard let id = pick.trackID, let stream = streams.first(where: { $0.id == id }) else {
            pendingEngineSubtitle = nil
            if pick == .off { player.selectSubtitleTrack(id: nil) }
            return
        }
        let tracks = player.subtitleTracks
        // A transcode's renditions carry only a language; the file's tracks join as the merge does.
        let match: Int? = if isTranscoding {
            (tracks.first { Self.sameLanguage($0.language, stream.languageCode ?? stream.language) }
                ?? (tracks.count == 1 ? tracks.first : nil))?.id
        } else {
            TrackMerge.engineTrack(forServer: id, engine: tracks.map(Self.mediaTrack),
                                   server: streams.filter(\.isSubtitle).map { MediaTrack(from: $0) })?.id
        }
        guard let match else { return }
        pendingEngineSubtitle = nil
        player.selectSubtitleTrack(id: match)
    }

    /// Direct play: the server's picks, else the saved intents, resolved on the engine's
    /// tracks so its audio-description and commentary flags count.
    private func pickStartingTracks() {
        needsStartingTracks = false
        let streams = serverStreams
        let audio = mediaAudio
        let chosenIndex = TrackIntentResolver.serverChosenAudioStreamID(
            in: streams, hasAudioIntent: TrackIntentStore.audioIntent != nil
        ).flatMap { id in streams.first { $0.id == id }?.index }
        let audioTrack = audio.first { chosenIndex != nil && $0.streamIndex == chosenIndex }
            ?? TrackIntentResolver.resolveAudio(intent: TrackIntentStore.effectiveAudioIntent, in: audio)
        if let audioTrack, audioTrack.id != player.currentAudioTrackId { player.selectAudioTrack(id: audioTrack.id) }

        let intent = TrackIntentStore.effectiveSubtitleIntent
        if let chosen = TrackIntentResolver.serverChosenSubtitleStreamID(in: streams, intent: intent) {
            pendingEngineSubtitle = .track(chosen)
            return
        }
        let subtitle = TrackIntentResolver.resolveSubtitle(
            intent: intent, in: mediaSubtitles, audioLanguage: audioTrack?.languageCode ?? audioTrack?.language)
        if subtitle?.id != player.currentSubtitleTrackId { player.selectSubtitleTrack(id: subtitle?.id) }
    }

    /// "eng" and "en" are the same language.
    private static func sameLanguage(_ a: String?, _ b: String?) -> Bool {
        func key(_ code: String?) -> String? {
            guard let code, !code.isEmpty else { return nil }
            return Locale.Language(identifier: code).languageCode?.identifier(.alpha2) ?? code.lowercased()
        }
        guard let a = key(a), let b = key(b) else { return false }
        return a == b
    }

    // MARK: - Reporting

    /// Reports on every transport change and after seeks land, plus every
    /// 10 s of playback; `.ended` reports stopped and scrobbles.
    private func observePlayer() {
        player.$state
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.stateChanged(state) }
            .store(in: &cancellables)

        player.$currentTime
            .receive(on: DispatchQueue.main)
            .sink { [weak self] time in self?.tick(time) }
            .store(in: &cancellables)

        player.$subtitleCues
            .receive(on: DispatchQueue.main)
            .sink { [weak self] cues in
                guard let self else { return }
                self.filterCuesChanged(cues, at: self.player.currentTime)
            }
            .store(in: &cancellables)

        player.$currentSubtitleTrackId
            .receive(on: DispatchQueue.main)
            .sink { [weak self] id in
                guard let self, id == self.pickedSubtitleID else { return }
                self.pickedSubtitleID = nil
            }
            .store(in: &cancellables)

        player.$audioTracks
            .combineLatest(player.$subtitleTracks)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyPendingEngineTracks() }
            .store(in: &cancellables)

        player.$isStalled
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.stallChanged($0) }
            .store(in: &cancellables)

        // A seek buffers by design; the grace runs from its start and from its landing.
        player.$pendingSeekTarget
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.stallTracker.noteSeekOrLoad(at: .now) }
            .store(in: &cancellables)

        player.$pendingSeekTarget
            .removeDuplicates()
            .dropFirst()
            .filter { $0 == nil }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.report(self.player.state == .playing ? "playing" : "paused")
            }
            .store(in: &cancellables)
    }

    func stateChanged(_ state: AetherPlayer.State) {
        pausedTimelineTask?.cancel()
        if isOver != (state == .ended) { isOver = state == .ended }
        if !isOver { endWaitTask?.cancel() }
        switch state {
        case .playing:
            hasPlayed = true
            reportedStopped = false
            report("playing")
        case .paused:
            report("paused")
            pausedTimelineTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(10))
                    guard !Task.isCancelled else { return }
                    self?.report("paused")
                }
            }
        case .ended:
            finishItem(at: max(player.duration, player.currentTime))
            if lookingUpNext {
                // The next episode is still being asked for: what the end offers waits for the answer.
                Task { [weak self] in
                    await self?.nextLookedUp()
                    guard let self, !self.ended, self.isOver else { return }
                    self.reachedTheEnd()
                }
            } else {
                reachedTheEnd()
            }
            waitOverTheEnd()
        case .failed:
            fallBackToTranscode()
        default:
            break
        }
    }

    func tick(_ time: TimeInterval) {
        // A load's clock reads 0 until it starts; an intro at 0 must not fire mid-reload.
        if !player.isStarting {
            evaluateAutoSkip(at: time)
            applyFilter(at: time)
            markWatchedAtTheCredits(time)
        }
        guard player.state == .playing else { return }
        let bucket = Int(time) / 10
        if bucket != lastReportBucket {
            lastReportBucket = bucket
            report("playing")
        }
    }

    private func report(_ state: String) {
        // A session must open with "playing": the engine holds paused while loading, and a
        // "paused" first reports a pause before the play ever began.
        guard !reportedStopped, state != "paused" || hasPlayed else { return }
        let request = request
        let time = player.currentTime
        let backend = backend
        Task { [weak self] in
            guard let reason = await backend.reportProgress(for: request, time: time, state: state),
                  let self, self.request.id == request.id, !self.reportedStopped else { return }
            self.endForServerTermination(reason)
        }
    }

    /// The server stopped this stream: stop and show its reason, with nothing to retry.
    private func endForServerTermination(_ reason: String) {
        reportedStopped = true
        pausedTimelineTask?.cancel()
        countdownTask?.cancel()
        upNextCountdown = nil
        player.stop()
        serverStopReason = reason
    }

    /// Where the title was left: until it has played, the player's clock is not its own (it reads 0
    /// while loading), so a title closed before its first frame is reported at its start offset and
    /// keeps its resume point, as on the Apple TV.
    private var leftAt: TimeInterval { hasPlayed ? player.currentTime : (request.startTime ?? 0) }

    private var runtime: TimeInterval { player.duration > 0 ? player.duration : request.item.durationSeconds }

    /// Marks the title watched once, the first time playback reaches its credits, as the Apple TV does.
    private func markWatchedAtTheCredits(_ time: TimeInterval) {
        guard watchedAt?.id != request.id, !reportedStopped,
              let point = RemediaMarkers.creditsPoint(
                markers: request.markers, chapters: request.item.Chapter ?? [], duration: runtime,
                guessesAFilm: request.item.type == "movie" && (queue == nil || upNextAsks)),
              time >= point else { return }
        watchedAt = (request.id, point)
        let request = request
        let backend = backend
        Task { await backend.markWatched(request) }
    }

    /// Stopped, then a scrobble when the viewer got past the watched ceiling or was left at or past
    /// the credits it was marked watched at.
    @discardableResult
    private func finishItem(at time: TimeInterval) -> Task<Void, Never>? {
        guard !reportedStopped else { return nil }
        reportedStopped = true
        let request = request
        let backend = backend
        let leftWatched = watchedAt.map { $0.id == request.id && time >= $0.time } ?? false
        let watched = leftWatched || (WatchProgressPolicy.progress(offsetSeconds: time, runtimeSeconds: runtime) ?? 0)
            >= WatchProgressPolicy.completionThreshold
        return Task {
            await backend.reportProgress(for: request, time: time, state: "stopped")
            if watched { await backend.markWatched(request) }
        }
    }

    // MARK: - Content filter

    /// The controls offer the filter's pause while filtering is on, never to a profile with limits.
    var offersFilterPause: Bool { contentFilter.isEnabled && !RemediaProfiles.activeHasLimits }
    /// The filter button's glyph is filled while the filter acts on this title.
    var filterActs: Bool { !contentFilter.isPaused && (contentFilterNotice == nil || contentFilter.hasSceneSkips) }

    /// Pauses filtering for this title only, or takes it up again.
    func setFilterPaused(_ paused: Bool) {
        contentFilter.setPaused(paused)
        applyFilter(at: player.currentTime)
    }

    /// The engine's lines as the filter has them; read again at every tick.
    func filterCuesChanged(_ cues: [AetherPlayer.SubtitleCue], at time: TimeInterval) {
        filterCues = cues
        applyFilter(at: time)
    }

    /// The Apple TV's step at each tick: the lines on screen (each as late as its Delay shows it),
    /// the unseen read and the notice, then a listed scene skipped and the player silenced while
    /// the filter mutes.
    private func applyFilter(at time: TimeInterval) {
        // Off for the title (read at its start), with nothing left to clear.
        if !contentFilter.isEnabled, silentSubtitleTrackId == nil, contentFilterNotice == nil,
           !contentFilter.isFilterMuting, !mutedByFilter { return }
        let delay = player.subtitleDelay
        readSubtitleImages(at: time, delay: delay)
        contentFilter.subtitleLinesDidChange(filterCues.compactMap { cue in
            let start = cue.startTime + delay, end = cue.endTime + delay
            guard end > time - 1, start < time + 6, let text = filterText(of: cue.body) else { return nil }
            return SubtitleLine(id: cue.id, start: start, end: end, text: text)
        })
        // A conversion's tracks give the filter no cues of their own: its file is read instead.
        let tracks = isTranscoding ? [] : mediaSubtitles
        let shown = selectedSubtitleID
        contentFilter.displayedSubtitleDidChange(
            streamKey: isTranscoding ? nil : tracks.first { $0.id == shown }?.subtitleKey, delay: delay)
        syncSilentSubtitleRead(tracks: tracks, shown: shown)
        if let target = contentFilter.timeDidUpdate(time) { Task { await player.seek(to: target, exact: true) } }
        if player.isMuted != contentFilter.isFilterMuting { player.setMuted(contentFilter.isFilterMuting) }
        mutedByFilter = contentFilter.isFilterMuting
    }

    private func filterText(of body: AetherPlayer.SubtitleCue.Body) -> String? {
        if case .image(let image, _) = body { return image.cgImage.flatMap(subtitleImageReader.text(for:)) }
        return VisionCaptions.plainText(of: body)
    }

    /// Starts, moves or ends the filter's unseen read, and works out the notice. Never saves a
    /// preference: the user's subtitles stay Off. Waits for the title's starting tracks.
    private func syncSilentSubtitleRead(tracks: [MediaTrack], shown: Int?) {
        let reading = VisionFilterReading.of(
            enabled: contentFilter.isEnabled, paused: contentFilter.isPaused, readsText: contentFilter.readsSubtitleText,
            hasLanguageSource: contentFilter.hasLanguageSource, tracks: tracks, shown: shown)
        if reading.notice != contentFilterNotice { contentFilterNotice = reading.notice }
        guard !needsStartingTracks, pendingEngineSubtitle == nil, reading.silent != silentSubtitleTrackId else { return }
        silentSubtitleTrackId = reading.silent
        player.unseenSubtitleTrackId = reading.silent
        // A track the user has on already holds the engine's one selection.
        if shown == nil { player.selectSubtitleTrack(id: reading.silent) }
    }

    /// Has the image lines around the playhead read, ahead of time so a line's words are known
    /// before it is spoken.
    private func readSubtitleImages(at time: TimeInterval, delay: TimeInterval) {
        let trackID = selectedSubtitleID ?? silentSubtitleTrackId
        guard contentFilter.isEnabled, !contentFilter.isPaused, !contentFilter.hasLanguageSource,
              contentFilter.readsSubtitleText, !isTranscoding,
              let track = mediaSubtitles.first(where: { $0.id == trackID }),
              ContentFilterSources.isReadable(track), !ContentFilterSources.isTextSubtitle(codec: track.codec)
        else { return subtitleImageReader.read([]) }
        let now = time - delay
        subtitleImageReader.read(filterCues.compactMap { cue in
            guard cue.endTime >= now, cue.startTime <= now + 30, case .image(let image, _) = cue.body else { return nil }
            return image.cgImage
        })
    }

    /// What the filter looks a title's list up by, as on the Apple TV.
    private func contentFilterItem() -> ContentFilterItem {
        let item = request.item
        let guids = item.Guid?.compactMap(\.id) ?? []
        let streams = item.Media?.first?.Part?.first?.Stream ?? []
        let transcript = ContentFilterSources.transcriptStream(in: streams).flatMap { stream in
            stream.key.flatMap(URL.init(string:)).map {
                ContentFilterItem.TranscriptSource(url: $0, format: stream.codec ?? "", streamKey: $0.absoluteString)
            }
        }
        return ContentFilterItem(
            ratingKey: item.ratingKey,
            imdbID: guids.lazy.compactMap { TitleMetadata.extractImdbId(from: $0) }.first,
            tmdbID: guids.lazy.compactMap { TitleMetadata.extractTmdbId(from: $0) }.first.map { String($0) },
            tvdbID: guids.lazy.compactMap { TitleMetadata.extractTvdbId(from: $0) }.first.map { String($0) },
            fileName: item.Media?.first?.Part?.first?.file.flatMap { ContentFilterItem.baseName(ofPath: $0) },
            duration: item.duration.map { TimeInterval($0) / 1000 },
            transcript: transcript)
    }

    // MARK: - Markers

    var activeMarker: TitleMarker? {
        let time = player.currentTime
        return request.markers.first {
            !skippedMarkerIDs.contains($0.stableID) && time >= $0.start && time < $0.end
        }
    }

    private func evaluateAutoSkip(at time: TimeInterval) {
        guard let marker = activeMarker,
              MarkerSkipMode.current(for: marker.type ?? "") == .automatic else { return }
        skip(marker)
    }

    func skip(_ marker: TitleMarker) {
        skippedMarkerIDs.insert(marker.stableID)
        objectWillChange.send()
        Task { await player.seek(to: marker.end, exact: true) }
    }

    // MARK: - Up Next

    /// Near the end: inside the credits marker, or the last 30 s. Only "Up Next" opens it early;
    /// the other choices wait for the end of the file.
    var isNearEnd: Bool {
        if isOver { return true }
        guard CreditsBehavior.current().showsUpNextAtCredits else { return false }
        if activeMarker?.type == "credits" { return true }
        let duration = player.duration
        return duration > 60 && player.currentTime >= duration - 30
    }

    func lookUpNextEpisode() {
        nextLookupTask?.cancel()
        if let queue {
            lookingUpNext = false
            nextEpisode = queue.next
            return
        }
        lookingUpNext = true
        let episode = request.item
        let request = request
        let backend = backend
        nextLookupTask = Task { [weak self] in
            let next = await backend.nextEpisode(after: episode, in: request)
            guard !Task.isCancelled, let self else { return }
            self.nextEpisode = next
            self.lookingUpNext = false
        }
    }

    /// Returns once the next episode has been asked for: through a lookup started again meanwhile,
    /// and not past one that was dropped with nothing after it.
    private func nextLookedUp() async {
        while lookingUpNext, !ended, let task = nextLookupTask {
            await task.value
            if task == nextLookupTask, lookingUpNext { return }
        }
    }

    /// The title is over and what follows is known: Up Next counts down, or with nothing next one
    /// title is offered, or the player returns to the page instead of the engine's cleared frame.
    private func reachedTheEnd() {
        startUpNextCountdown()
        if nextEpisode == nil {
            if Self.offersAlsoLike(hasQueue: queue != nil) { offerAlsoLike() } else { onFinished?() }
        }
    }

    private func startUpNextCountdown() {
        let seconds = AutoplayCountdown.current.rawValue
        guard nextEpisode != nil, !upNextDismissed, seconds > 0,
              AutoplayLimit.current.allowsAutoplay(afterEpisodesInARow: episodesInARow),
              // After a film of its collection, Up Next asks and waits.
              !upNextAsks else { return }
        countdownTask?.cancel()
        upNextCountdown = seconds
        countdownTask = Task { [weak self] in
            while let remaining = self?.upNextCountdown, remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.upNextCountdown = remaining - 1
            }
            guard !Task.isCancelled, let self, let next = self.nextEpisode else { return }
            self.switchItem(to: next, queueIndex: self.queue.map { $0.index + 1 }, autoplayed: true)
        }
    }

    /// The pick after a title with nothing next, asked as whoever is watching. A pick that is late,
    /// or none, returns to the page: a title that is over would stand on its last frame.
    /// Nothing is offered after the last title of a list the viewer chose (a playlist, a collection's films).
    static func offersAlsoLike(hasQueue: Bool) -> Bool { !hasQueue }

    private func offerAlsoLike() {
        guard alsoLike == nil, let playback = request.providerPlayback else {
            onFinished?()
            return
        }
        let detail = playback.detail
        let provider = playback.provider
        let ref = playback.item.ref
        alsoLikeTask?.cancel()
        alsoLikeTask = Task { [weak self] in
            let pick = await withTaskGroup(of: RemediaAlsoLike.Pick?.self) { group in
                group.addTask { await RemediaAlsoLike.load(after: detail, besides: [ref], from: provider) }
                group.addTask {
                    try? await Task.sleep(for: RemediaAlsoLike.patience)
                    return nil
                }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
            guard let self, !Task.isCancelled, !self.ended else { return }
            if let pick { self.alsoLike = pick } else { self.onFinished?() }
        }
    }

    func playAlsoLike() {
        guard let pick = alsoLike else { return }
        onPlayAlsoLike?(pick.plays)
    }

    /// The card's Dismiss: the title is over, so the player closes.
    func dismissAlsoLike() { onFinished?() }

    /// How long a card that does not count down waits over a title that is over.
    static var endWait: Duration = .seconds(60)

    func cancelUpNext() {
        countdownTask?.cancel()
        upNextCountdown = nil
        upNextDismissed = true
        // Over the last frame there is nothing left to show: the player closes.
        if isOver { onFinished?() }
    }

    /// A card over a title that is over and counting nothing down closes the player after
    /// `endWait` with nothing pressed, as the Apple TV's does; a countdown that runs is left alone.
    private func waitOverTheEnd() {
        endWaitTask?.cancel()
        endWaitTask = Task { [weak self] in
            try? await Task.sleep(for: Self.endWait)
            guard let self, !Task.isCancelled, !self.ended, self.isOver, self.upNextCountdown == nil else { return }
            self.onFinished?()
        }
    }

    func playNext() {
        guard let next = nextEpisode else { return }
        switchItem(to: next, queueIndex: queue.map { $0.index + 1 })
    }

    /// The episodes panel's pick: another episode of the season (or the next season's opener).
    func playEpisode(_ episode: MediaItem) {
        guard queue == nil, episode.ref.itemID != request.item.ratingKey else { return }
        switchItem(to: ProviderPlaybackMetadata.listing(item: episode), queueIndex: nil)
    }

    /// Reads the playing episode's season, as the Apple TV's Up Next pane does.
    private func loadSeason() {
        seasonTask?.cancel()
        seasonEpisodes = []
        guard queue == nil, request.item.type == "episode", let playback = request.providerPlayback else { return }
        let current = playback.detail.item
        let provider = playback.provider
        let backend = backend
        seasonTask = Task { [weak self] in
            let upNext = await EpisodePicker.upNext(after: current, provider: provider)
            guard !Task.isCancelled, let self else { return }
            var episodes = upNext.season
            // Season finale: the next season's opener is the up-next row.
            if let next = upNext.next, next.parentRef != current.parentRef { episodes.append(next) }
            (backend as? ProviderBackend)?.register(episodes)
            self.seasonEpisodes = episodes
        }
    }

    /// The Playlist pane's pick, by position: a title can be in the list twice.
    func playEntry(at index: Int) {
        guard let queue, queue.entries.indices.contains(index), index != queue.index else { return }
        switchItem(to: queue.entries[index], queueIndex: index)
    }

    private func switchItem(to next: TitleMetadata, queueIndex: Int?, autoplayed: Bool = false) {
        episodesInARow = autoplayed ? episodesInARow + 1 : 1
        countdownTask?.cancel()
        endWaitTask?.cancel()
        upNextCountdown = nil
        pausedTimelineTask?.cancel()
        nextTask?.cancel()
        reloadTask?.cancel()
        longStallTask?.cancel()
        let previous = request
        nextTask = Task { [weak self] in
            // Up Next decides Home or Away again; a fresh reading is reused.
            guard let self else { return }
            let nextRequest: PlaybackRequest
            do {
                nextRequest = try await backend.upNextPlayback(for: next, quality: nil, previous: previous)
            } catch {
                return
            }
            guard !Task.isCancelled, !ended else { return }
            // Only now is the title left: a next title that cannot be had leaves it playing, and reported.
            let finish = finishItem(at: leftAt)
            let backend = backend
            Task {
                await finish?.value
                await backend.stopTranscode(previous)
            }
            request = nextRequest
            scrubPicture.clear()
            if let queueIndex { queue?.jump(to: queueIndex) }
            chosenAudioID = nil
            chosenSubtitle = nil
            didFallBack = false
            stallTracker = StallTracker()
            nextEpisode = nil
            alsoLike = nil
            upNextDismissed = false
            skippedMarkerIDs = []
            watchedAt = nil
            lastReportBucket = -1
            reportedStopped = false
            serverStopReason = nil
            lookUpNextEpisode()
            loadSeason()
            await load(startsItem: true)
        }
    }
}
