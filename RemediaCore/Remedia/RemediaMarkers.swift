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

    nonisolated(unsafe) static var note: (String) -> Void = { DiagLog.notice(.playback, $0) }
}
