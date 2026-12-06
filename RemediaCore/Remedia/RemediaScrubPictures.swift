// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaScrubPictures.swift
//  Remedia
//
//  The picture over the bar while a title is scrubbed, where a server made pictures for it
//  ahead of time (Jellyfin's trickplay): a scrub shows the server's pictures where it has them.
//
//  The player asked for them already, a request for every scrub step, and showed whichever answer
//  landed last. Seen on 2026-11-13 against a Jellyfin 12.4.0 whose sheets took two seconds: the
//  box over the bar stayed empty for three seconds, then showed a moment the scrub had left half
//  a minute before, and later jumped back by fifty seconds. Here one request is out at a time
//  and the newest step is the next one asked for, as the player does for the engine's frames. A
//  picture that lands after the scrub is over is not shown.
//
//  The pictures are cut from the file and the server's conversion keeps the file's clock, so a
//  title that plays as a conversion has them too. It had no scrub picture at all before: the
//  engine never sees its file.
//
//  Where the server has none for the version that plays, the caller is handed nil and shows a
//  frame the engine decodes from the file, as before.
//
//  The log says once a title where its scrub pictures come from, written at the first scrub:
//
//      Scrub pictures: the server's trickplay, 320x180, one every 10 s, 180 in sheets of 100;
//          first picture after 0.21 s
//      Scrub pictures: the engine's frames: the server gave no trickplay for this version
//
//  and again only when that reads differently (a sheet that does not come, the title carried on
//  as a conversion). No title, file, address or language is in it.
//

import CoreGraphics
import Foundation

/// The log's words for where a title's scrub pictures come from.
enum RemediaScrubLine {
    /// `trickplay` is how the server cut the playing version, nil where it gave nothing. `came`
    /// says whether the picture just asked for came, and `engine` whether the engine has the
    /// file (it does not for a conversion).
    static func source(trickplay: JFTrickplayInfo?, came: Bool, engine: Bool) -> String {
        let noEngine = "a conversion has no frames of the engine's"
        guard let cut = trickplay else {
            let none = "the server gave no trickplay for this version"
            return engine ? "the engine's frames: " + none : "none: \(none), and \(noEngine)"
        }
        let server = "the server's trickplay, \(cut.width)x\(cut.height), one every \(number(Double(cut.interval) / 1000)) s, "
            + "\(cut.thumbnailCount) in sheets of \(cut.tileWidth * cut.tileHeight)"
        if came { return server }
        return server + ", but a sheet did not come" + (engine ? ": the engine's frames instead" : ", and \(noEngine)")
    }

    /// The whole line. `firstAfter` is how long the title's first picture took, listing and all.
    static func line(_ source: String, firstAfter: Duration?) -> String {
        guard let wait = firstAfter else { return "Scrub pictures: " + source }
        let seconds = Double(wait.components.seconds) + Double(wait.components.attoseconds) / 1e18
        return "Scrub pictures: \(source); first picture after \(String(format: "%.2f", seconds)) s"
    }

    /// 10, 2.5: the same in every language of the device.
    private static func number(_ value: Double) -> String {
        var text = String(format: "%.3f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}

/// The server's pictures for the title that plays. One per player, in place of
/// `ScrubPreviewHolder`, which the iPhone and Mac apps still use.
@MainActor
final class RemediaScrubPictures {
    private struct Step {
        let seconds: TimeInterval
        let playback: ProviderPlayback
        let engine: Bool
    }

    /// The title whose pictures are held: server, item and version.
    private var title: String?
    /// What the server lists for it, asked once.
    private var listing: Task<(any ScrubPreviewSource)?, Never>?
    /// The newest scrub step with no picture yet.
    private var wanted: Step?
    private var loop: Task<Void, Never>?
    /// What the log last said of this title.
    private var said: String?
    var write: (String) -> Void = { DiagLog.notice(.playback, $0) }

    /// The picture for a scrub step. `show` gets it with the step's time, or nil where the server
    /// has none and the engine's frame is wanted. While a picture is on its way, only the newest
    /// step is kept: it is asked for next, and the picture that came meanwhile is shown first,
    /// since it is the nearest there is.
    func want(_ seconds: TimeInterval, for playback: ProviderPlayback, engine: Bool,
              show: @escaping (_ picture: CGImage?, _ seconds: TimeInterval) -> Void) {
        wanted = Step(seconds: seconds, playback: playback, engine: engine)
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled, let self, let step = self.wanted {
                self.wanted = nil
                let asked = ContinuousClock.now
                let pictures = await self.pictures(for: step.playback)
                let picture = await pictures?.image(at: step.seconds)
                // A stopped loop was already replaced by `stop`.
                guard !Task.isCancelled else { return }
                self.say(pictures, came: picture != nil, engine: step.engine, asked: asked)
                show(picture, step.seconds)
            }
            if !Task.isCancelled { self?.loop = nil }
        }
    }

    /// The scrub is over. A picture still on its way is not shown; its sheet is kept all the same.
    func stop() {
        loop?.cancel()
        loop = nil
        wanted = nil
    }

    /// One picture for whoever asks, such as a chapter's still. Several may ask together.
    func image(at seconds: Double, for playback: ProviderPlayback?) async -> CGImage? {
        guard let playback else { return nil }
        return await pictures(for: playback)?.image(at: seconds)
    }

    /// Another title plays: the pictures of the last one are let go.
    func clear() {
        stop()
        listing?.cancel()
        listing = nil
        title = nil
        said = nil
    }

    private func pictures(for playback: ProviderPlayback) async -> (any ScrubPreviewSource)? {
        let item = playback.item.ref
        let version = playback.stream.source.id
        let key = "\(item.providerID)|\(item.itemID)|\(version)"
        if key != title {
            listing?.cancel()
            said = nil
            title = key
            let provider = playback.provider
            listing = Task { await provider.scrubPreviews(for: item, sourceID: version) }
        }
        return await listing?.value
    }

    private func say(_ pictures: (any ScrubPreviewSource)?, came: Bool, engine: Bool, asked: ContinuousClock.Instant) {
        let source = RemediaScrubLine.source(trickplay: (pictures as? RemediaTrickplaySheets)?.info, came: came, engine: engine)
        guard source != said else { return }
        write(RemediaScrubLine.line(source, firstAfter: said == nil && came ? ContinuousClock.now - asked : nil))
        said = source
    }
}
