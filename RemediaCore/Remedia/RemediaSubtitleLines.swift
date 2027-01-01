// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// A title's subtitle lines, read whole from its server: the server hands out an embedded text track as
/// it does a file of its own. Picture subtitles hold no words.
extension JellyfinProvider {
    /// The lines, and the version of the title they belong to. nil: it has no text subtitles.
    func remediaSubtitleLines(of ref: MediaItemRef,
                              preferred: [String] = Locale.preferredLanguages) async throws -> (sourceID: String, cues: [SubtitleCue])? {
        let item: JFItem = try await client.get("Items/\(ref.itemID)")
        // The first version that has words: a film's other files may hold pictures alone.
        guard let (sourceID, index) = (item.mediaSources ?? []).lazy.compactMap({ source in
            source.id.flatMap { id in Self.remediaTextSubtitle(source.mediaStreams ?? [], preferred: preferred).map { (id, $0) } }
        }).first else { return nil }
        guard let data = await client.bytes("Videos/\(ref.itemID)/\(sourceID)/Subtitles/\(index)/Stream.srt") else {
            throw MediaProviderError.unreachable
        }
        return (sourceID, await Self.remediaCues(data))
    }

    /// Off the main actor: a long film has a couple of thousand lines.
    @concurrent
    private nonisolated static func remediaCues(_ data: Data) async -> [SubtitleCue] {
        (try? SRTParser().parse(String(decoding: data, as: UTF8.self)))?.cues ?? []
    }

    /// The viewer's language, then English, then any; full subtitles over forced ones and those for the
    /// hard of hearing.
    private nonisolated static func remediaTextSubtitle(_ streams: [JFMediaStream], preferred: [String]) -> Int? {
        func code(_ language: String?) -> String? {
            language.flatMap { Locale.Language(identifier: $0).languageCode?.identifier(.alpha2) }
        }
        let wanted = preferred.first.flatMap(code)
        func rank(_ stream: JFMediaStream) -> Int {
            let language = code(stream.language)
            let place = language != nil && language == wanted ? 0 : language == "en" ? 1 : language == nil ? 2 : 3
            return place * 4 + (stream.isForced == true ? 2 : 0) + (stream.isHearingImpaired == true ? 1 : 0)
        }
        return streams.filter { $0.type == "Subtitle" && $0.isTextSubtitleStream == true && $0.index != nil }
            .min { rank($0) < rank($1) }?.index
    }
}
