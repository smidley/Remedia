// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//  Merges the engine's tracks (selectable stream ids) with the server's streams (labels) at
//  load, so there is one id space. The join key is the container stream index: the
//  engine's `TrackInfo.id` is the FFmpeg stream index, and the server's stream carries it as
//  `TitleStream.index`. Ordinals would shift wherever the server lists a stream FFmpeg never
//  exposes. External sidecars pair by registration order.

import Foundation

enum TrackMerge {

    /// Merge the engine's audio tracks with the server's audio streams.
    static func mergeAudio(engine: [MediaTrack], server: [MediaTrack]) -> [MediaTrack] {
        let byIndex = indexServerStreams(server)
        return engine.map { track in
            enrich(track, with: track.streamIndex.flatMap { byIndex[$0] })
        }
    }

    /// Merge the engine's subtitle tracks with the server's subtitle streams.
    ///
    /// External sidecars have no stream index, so they pair with the server's sidecars in
    /// the order `aetherExternalSubtitles()` registered them.
    static func mergeSubtitles(engine: [MediaTrack], server: [MediaTrack]) -> [MediaTrack] {
        let byIndex = indexServerStreams(server.filter { $0.subtitleKey == nil })
        let externalServer = server.filter { $0.subtitleKey != nil }
        var externalOrdinal = 0

        return engine.map { track in
            if track.isExternal {
                let counterpart = externalOrdinal < externalServer.count ? externalServer[externalOrdinal] : nil
                externalOrdinal += 1
                return enrich(track, with: counterpart)
            }
            return enrich(track, with: track.streamIndex.flatMap { byIndex[$0] })
        }
    }

    // MARK: - Picks across the two lists

    /// The server stream id for an engine track, joined as the merge joins them. Sidecars pair
    /// only when every one was registered: a download that lost one would shift the rest.
    static func serverID(forEngine id: Int, engine: [MediaTrack], server: [MediaTrack]) -> Int? {
        guard let track = engine.first(where: { $0.id == id }) else { return nil }
        if track.isExternal {
            let sidecars = server.filter { $0.subtitleKey != nil }
            let registered = engine.filter(\.isExternal)
            guard registered.count == sidecars.count,
                  let ordinal = registered.firstIndex(where: { $0.id == id }) else { return nil }
            return sidecars[ordinal].id
        }
        return track.streamIndex.flatMap { index in
            server.first { $0.subtitleKey == nil && $0.streamIndex == index }?.id
        }
    }

    /// The engine track for a server stream id: the inverse of `serverID(forEngine:)`.
    static func engineTrack(forServer id: Int, engine: [MediaTrack], server: [MediaTrack]) -> MediaTrack? {
        guard let position = server.firstIndex(where: { $0.id == id }) else { return nil }
        let stream = server[position]
        if stream.subtitleKey != nil {
            let ordinal = server[..<position].count { $0.subtitleKey != nil }
            let registered = engine.filter(\.isExternal)
            guard registered.count == server.count(where: { $0.subtitleKey != nil }) else { return nil }
            return registered[ordinal]
        }
        return stream.streamIndex.flatMap { index in
            engine.first { !$0.isExternal && $0.streamIndex == index }
        }
    }

    /// The server's streams keyed by container stream index. Streams with no index are
    /// dropped; duplicate indices keep the first.
    private static func indexServerStreams(_ server: [MediaTrack]) -> [Int: MediaTrack] {
        var map: [Int: MediaTrack] = [:]
        for track in server {
            guard let index = track.streamIndex else { continue }
            if map[index] == nil { map[index] = track }
        }
        return map
    }

    // MARK: - Enrichment

    /// Folds the server's labels onto an engine track, keeping the engine's `id` (the selection
    /// key). Name prefers the server's; forced/SDH/default flags are OR'd; codec and channels
    /// prefer the engine, since the server's scan can go stale when a file is replaced in place.
    private static func enrich(_ engineTrack: MediaTrack, with serverTrack: MediaTrack?) -> MediaTrack {
        guard let serverTrack else { return engineTrack }

        return MediaTrack(
            id: engineTrack.id,                       // engine index — the selection key
            name: preferredName(engine: engineTrack, server: serverTrack),
            language: serverTrack.language ?? engineTrack.language,
            languageCode: serverTrack.languageCode ?? engineTrack.languageCode,
            codec: engineTrack.codec ?? serverTrack.codec,
            isDefault: engineTrack.isDefault || serverTrack.isDefault,
            isForced: engineTrack.isForced || serverTrack.isForced,
            isHearingImpaired: engineTrack.isHearingImpaired || serverTrack.isHearingImpaired,
            isCommentary: engineTrack.isCommentary,   // engine-only flag
            isAudioDescription: engineTrack.isAudioDescription,
            extendedDisplayTitle: serverTrack.extendedDisplayTitle,
            title: serverTrack.title ?? engineTrack.title,
            channels: engineTrack.channels ?? serverTrack.channels,
            profile: serverTrack.profile,
            subtitleKey: serverTrack.subtitleKey,
            streamIndex: engineTrack.streamIndex,
            isExternal: engineTrack.isExternal
        )
    }

    /// The server's display title, unless it has nothing usable, in which case keep
    /// whatever the engine synthesized (localized language name, or codec).
    private static func preferredName(engine: MediaTrack, server: MediaTrack) -> String {
        let serverTrackName = server.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return serverTrackName.isEmpty ? engine.name : serverTrackName
    }
}
