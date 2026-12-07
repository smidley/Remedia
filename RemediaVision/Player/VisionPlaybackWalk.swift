// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

#if DEBUG
import Foundation

extension VisionPlaybackController {
    private static var walkStarted = false

    /// `REMEDIA_VISION_BACKDROP=<path>`: a picture on disk the cinema takes its light from.
    static var walkBackdrop: URL? {
        ProcessInfo.processInfo.environment["REMEDIA_VISION_BACKDROP"].map(URL.init(fileURLWithPath:))
    }

    /// A walk in a simulator plays a file on disk with no server: `REMEDIA_VISION_PLAY=<path>` at
    /// launch, `REMEDIA_VISION_SUBTITLES=1` to turn its first subtitle track on, `REMEDIA_VISION_CINEMA=1`
    /// to go Away a few seconds later, and `REMEDIA_VISION_BACK=1` to come back to the room after that.
    /// `REMEDIA_VISION_SCRUB=<seconds>` pauses and holds a drag of the seek bar at that time, as a
    /// finger would, so the picture over the bar can be seen (a simulator cannot be made to drag).
    /// `REMEDIA_VISION_RESUME=<seconds>` starts it from a resume point, `REMEDIA_VISION_QUEUE=<n>` plays it
    /// as the first of a list of n (`REMEDIA_VISION_COLLECTION=1`: a collection's), and
    /// `REMEDIA_VISION_PANE=info|queue|details|subtitles|audio|speed` opens that panel of the controls.
    /// Debug builds only.
    func playForWalk() {
        let environment = ProcessInfo.processInfo.environment
        // The browse window appears again on leaving the cinema; the walk starts once.
        guard let path = environment["REMEDIA_VISION_PLAY"], !Self.walkStarted else { return }
        Self.walkStarted = true
        var request = PlaybackRequest(
            item: TitleMetadata(ratingKey: "walk", title: "Walk"), url: URL(fileURLWithPath: path), headers: [:],
            markers: [], serverURL: "", token: "", quality: .original, plan: .original, sourceKbps: nil,
            mediaIndex: 0, transcodeSessionID: nil)
        request.startTime = environment["REMEDIA_VISION_RESUME"].flatMap(TimeInterval.init)
        let count = environment["REMEDIA_VISION_QUEUE"].flatMap(Int.init) ?? 0
        let queue = count > 1 ? PlayQueue(entries: (1...count).map { TitleMetadata(ratingKey: "walk\($0)", title: "Walk \($0)") },
                                          startingAt: 0) : nil
        let title = VisionPlayback(request: request, backend: WalkBackend(), queue: queue)
        if queue != nil, environment["REMEDIA_VISION_COLLECTION"] == "1" { title.queueName = String(localized: "Collection") }
        start(title)
        if environment["REMEDIA_VISION_SUBTITLES"] == "1" {
            Task {
                try? await Task.sleep(for: .seconds(2))
                title.selectSubtitle(title.subtitleTracks.first?.id)
            }
        }
        if let seconds = environment["REMEDIA_VISION_SCRUB"].flatMap(TimeInterval.init) {
            Task {
                try? await Task.sleep(for: .seconds(3))
                title.pause()
                try? await Task.sleep(for: .seconds(3))
                title.scrub(to: seconds)
            }
        }
        guard environment["REMEDIA_VISION_CINEMA"] == "1" else { return }
        Task {
            try? await Task.sleep(for: .seconds(4))
            switchMode()
            // `REMEDIA_VISION_SEAT=front|middle|back`: change seat mid-play, as the Seat menu does.
            if let seat = environment["REMEDIA_VISION_SEAT"].flatMap(VisionCinemaSeat.init(rawValue:)) {
                try? await Task.sleep(for: .seconds(6))
                seat.save()
            }
            guard environment["REMEDIA_VISION_BACK"] == "1" else { return }
            try? await Task.sleep(for: .seconds(8))
            switchMode()
        }
    }
}

/// Answers nothing: a file on disk has no server behind it.
private final class WalkBackend: PlayerBackend {
    func upNextPlayback(for item: TitleMetadata, quality: StreamingQuality?,
                        previous: PlaybackRequest?) async throws -> PlaybackRequest { throw MediaProviderError.notFound }
    func reloadedPlayback(of request: PlaybackRequest, quality: StreamingQuality, plan: StreamPlan?,
                          at time: TimeInterval, streams: TrackPicks?) async throws -> PlaybackRequest { request }
    func requestWithNewSubtitle(_ request: PlaybackRequest, known: Set<Int>,
                                at time: TimeInterval) async throws -> (request: PlaybackRequest, trackID: Int)? { nil }
    func reportProgress(for request: PlaybackRequest, time: TimeInterval, state: String) async -> String? { nil }
    func markWatched(_ request: PlaybackRequest) async {}
    func nextEpisode(after episode: TitleMetadata, in request: PlaybackRequest) async -> TitleMetadata? { nil }
    func stopTranscode(_ request: PlaybackRequest) async {}
    func openPlaySession(_ request: PlaybackRequest) async {}
    func selectStream(_ picks: TrackPicks, in request: PlaybackRequest) async {}
    func artworkURL(for item: TitleMetadata, kind: AppSession.ArtworkKind, width: Int, height: Int) -> URL? { nil }
    func imageURL(path: String?, width: Int, height: Int, serverID: String?) -> URL? { nil }
    func watchStateDidChange() async {}
}
#endif
