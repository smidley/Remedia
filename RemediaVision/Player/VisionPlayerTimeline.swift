// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import CoreGraphics
import Foundation

/// A chapter of the title that plays, as the player's chapter list shows it.
struct VisionChapter: Identifiable, Equatable {
    /// The chapter's place in the title's list.
    let id: Int
    let name: String
    let start: TimeInterval
    /// The server's picture of the chapter; nil where it gives none.
    let imageURL: URL?
}

/// The picture over the seek bar while it is dragged: the server's trickplay where it has made
/// it for the version that plays, else a frame the engine decodes. The tvOS player's rule: one
/// request out at a time, the newest step is the next asked for, and a picture that lands after
/// the drag ended is not shown.
@MainActor
final class VisionScrubPicture: ObservableObject {
    @Published private(set) var picture: CGImage?
    /// Whether the picture's box shows: from a drag's first step until it is let go.
    @Published private(set) var isShowing = false
    /// The time the drag stands at.
    @Published private(set) var time: TimeInterval = 0
    private let pictures = RemediaScrubPictures()
    private let engineFrame: (TimeInterval) async -> CGImage?
    private var scrubbing = false
    private var engineWanted: TimeInterval?
    private var engineLoop: Task<Void, Never>?

    init(engineFrame: @escaping (TimeInterval) async -> CGImage?) {
        self.engineFrame = engineFrame
    }

    /// The picture for a step of the drag. With no server playback (nothing to ask for trickplay),
    /// the engine's frame. `engine` says whether the engine has the file: a server conversion
    /// has no frames of the engine's.
    func want(_ seconds: TimeInterval, for playback: ProviderPlayback?, engine: Bool) {
        scrubbing = true
        time = seconds
        if !isShowing { isShowing = true }
        guard let playback else {
            if engine { fromEngine(seconds) }
            return
        }
        pictures.want(seconds, for: playback, engine: engine) { [weak self] still, time in
            guard let self, self.scrubbing else { return }
            if let still { self.picture = still } else if engine { self.fromEngine(time) }
        }
    }

    /// The drag is over: nothing on its way is shown.
    func stop() {
        scrubbing = false
        isShowing = false
        pictures.stop()
        engineLoop?.cancel()
        engineLoop = nil
        engineWanted = nil
        picture = nil
    }

    /// Another title plays: the last one's pictures are let go.
    func clear() {
        stop()
        pictures.clear()
    }

    /// Latest wins: while a decode runs only the newest step is kept.
    private func fromEngine(_ seconds: TimeInterval) {
        engineWanted = seconds
        guard engineLoop == nil else { return }
        engineLoop = Task { [weak self] in
            while !Task.isCancelled, let self, self.scrubbing, let wanted = self.engineWanted {
                self.engineWanted = nil
                let frame = await self.engineFrame(wanted)
                if !Task.isCancelled, self.scrubbing, let frame { self.picture = frame }
            }
            // A cancelled loop was already replaced by `stop`.
            if !Task.isCancelled { self?.engineLoop = nil }
        }
    }
}

extension VisionPlayback {
    /// Whether the controls offer the chapter list.
    var showsChapters: Bool { !(request.item.Chapter ?? []).isEmpty }

    /// The title's chapters, from its metadata, each with the server's picture where it has one.
    var chapters: [VisionChapter] {
        let pictures = request.providerPlayback?.detail.chapters ?? []
        return (request.item.Chapter ?? []).enumerated().map { place, chapter in
            let picture = chapter.index.flatMap { pictures.indices.contains($0 - 1) ? pictures[$0 - 1].thumbnailURL : nil }
            return VisionChapter(id: place, name: chapter.tag ?? String(localized: "Chapter \(place + 1)"),
                                 start: TimeInterval(chapter.startTimeOffset ?? 0) / 1000, imageURL: picture)
        }
    }

    /// The place in `chapters` of the chapter that plays at `time`.
    func playingChapter(at time: TimeInterval) -> Int? {
        let length = player.duration > 0 ? player.duration : request.item.durationSeconds
        return RemediaChapterProgress.playing(at: time, in: request.item.Chapter ?? [], of: length)?.index
    }

    func playChapter(_ chapter: VisionChapter) {
        Task { await player.seek(to: chapter.start, exact: true) }
    }

    /// A step of the seek bar's drag.
    func scrub(to seconds: TimeInterval) { scrubPicture.want(seconds, for: request.providerPlayback, engine: route == .aether) }
    func endScrub() { scrubPicture.stop() }
}
