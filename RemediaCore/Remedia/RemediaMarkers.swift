import Foundation

/// What Remedia makes of the skip markers a server sends, so that a Skip Recap button does not
/// show up and stay through a short episode.
nonisolated enum RemediaMarkers {
    /// A "previously on" recap opens a title: one that ends past the middle is no recap, and
    /// gets no button. `duration` 0 is unknown, and judges nothing.
    static func readsAsRecap(_ marker: TitleMarker, duration: TimeInterval) -> Bool {
        duration <= 0 || marker.endTimeSeconds <= duration / 2
    }

    /// One line for the log: each marker's kind and span, and the title's length, in whole
    /// seconds. A kind is the app's own word, and there is no title.
    static func line(_ markers: [TitleMarker], duration: TimeInterval) -> String {
        let spans = markers.map { marker -> String in
            let kind = marker.isIntro ? "intro" : marker.isCredits ? "credits" : marker.isRecap ? "recap"
                : marker.isCommercial ? "ad" : "other"
            let ignored = marker.isRecap && !readsAsRecap(marker, duration: duration) ? " (ignored, past the middle)" : ""
            return "\(kind) \(Int(marker.startTimeSeconds))-\(Int(marker.endTimeSeconds)) s\(ignored)"
        }
        return "Markers: \(spans.isEmpty ? "none" : spans.joined(separator: ", ")); the title is \(Int(duration)) s"
    }

    /// Where the credits start when the server marks none: the first chapter named for them
    /// ("End Credits", "Credits", "Outro", never "Opening Credits") in the title's second half that
    /// reads as end credits. Nil when no chapter says so.
    static func creditsStart(_ chapters: [TitleChapter], duration: TimeInterval) -> TimeInterval? {
        chapters.compactMap { chapter -> TimeInterval? in
            guard let name = chapter.tag?.lowercased(), let ms = chapter.startTimeOffset,
                  name.contains("credits") || name == "outro" || name == "end titles",
                  !name.contains("open") else { return nil }
            let start = TimeInterval(ms) / 1000
            guard start * 2 >= duration else { return nil }  // in the second half, so a short title is not cut at its start
            let marker = TitleMarker(id: nil, type: "credits", startTimeOffset: ms, endTimeOffset: ms + 1)
            return MarkerRules.readsAsEndCredits(marker, duration: duration) ? start : nil
        }.min()
    }

    /// With nothing to go by, a film's credits are guessed to start three minutes from its end.
    /// ponytail: a fixed guess, can land in a long final scene; the server's credits marker or a
    /// credits chapter wins wherever there is one. A film of ten minutes or less is not guessed.
    static func guessedCreditsStart(ofAFilmLasting duration: TimeInterval) -> TimeInterval? {
        duration > 600 ? duration - 180 : nil
    }

    /// Where a title's credits start, which is where it counts as watched: the server's credits marker
    /// that reads as end credits (a title with credits markers goes by them alone), else a chapter named
    /// for the credits, else three minutes from the end of a film whose Up Next asks (`guessesAFilm`).
    /// Nil when nothing says.
    static func creditsPoint(markers: [TitleMarker], chapters: [TitleChapter], duration: TimeInterval,
                             guessesAFilm: Bool) -> TimeInterval? {
        guard !markers.contains(where: \.isCredits) else {
            return MarkerRules.upNextCredits(markers, duration: duration)?.startTimeSeconds
        }
        guard duration > 0 else { return nil }
        return creditsStart(chapters, duration: duration)
            ?? (guessesAFilm ? guessedCreditsStart(ofAFilmLasting: duration) : nil)
    }

    nonisolated(unsafe) static var note: (String) -> Void = { DiagLog.notice(.playback, $0) }
}
