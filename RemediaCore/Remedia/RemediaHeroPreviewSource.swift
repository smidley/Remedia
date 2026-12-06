// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// A clip a top picture can preview for its title: one of the title's trailers on its
/// Jellyfin server, or one of its theme videos. For a title that has both, the trailer plays
/// first, and then its theme videos.
nonisolated struct RemediaHeroClip: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case trailer, theme }
    let ref: MediaItemRef
    let kind: Kind

    /// A title's clips in the order to try them: its trailers, the shortest first (a preview's
    /// trailer should be very short) and one of no known length after the others, then its theme
    /// videos as the server lists them. Each clip once, and never one of `titleIDs`, the title and
    /// its series: a title is never its own preview.
    static func ordered(trailers: [JFItem], themes: [JFItem], providerID: String,
                        excluding titleIDs: Set<String>) -> [Self] {
        let length: (JFItem) -> Int64 = { $0.runTimeTicks.flatMap { $0 > 0 ? $0 : nil } ?? .max }
        let trailers = trailers.enumerated()
            .sorted { (length($0.element), $0.offset) < (length($1.element), $1.offset) }.map(\.element)
        var seen = titleIDs
        return [(trailers, Kind.trailer), (themes, Kind.theme)].flatMap { items, kind in
            items.compactMap { item in
                guard let id = item.id, !id.isEmpty, seen.insert(id).inserted else { return nil }
                return Self(ref: MediaItemRef(providerID: providerID, itemID: id), kind: kind)
            }
        }
    }
}

extension JellyfinProvider {
    /// The clips of a title in a top picture, each request asked as the user, so the server lists
    /// what that user may see. Only a film, a show, a season or an episode has any. A season's and
    /// an episode's trailers are their series', and their themes the ones they inherit. A trailer
    /// on a website (the server's RemoteTrailers) is never one. A list the server will not give
    /// counts as empty, so trailers that cannot be listed do not hide the themes.
    ///
    /// `themesOfAnyKind` is for a title's own page, which played a theme video for a title of any kind
    /// its server has one for (a music video, a home video) before it played trailers, and still does:
    /// a title of another kind then has its theme videos, and is asked for no trailer.
    func remediaHeroClips(for ref: MediaItemRef, themesOfAnyKind: Bool = false) async throws -> [RemediaHeroClip] {
        guard ref.providerID == id else { return [] }
        let user = [URLQueryItem(name: "userId", value: userID)]
        let title: JFItem = try await client.get("Items/\(ref.itemID)", user)
        let hasTrailers = ["Movie", "Series", "Season", "Episode"].contains(title.type ?? "")
        guard hasTrailers || themesOfAnyKind else { return [] }
        try Task.checkCancellation()
        let owner = ["Season", "Episode"].contains(title.type ?? "") ? title.seriesId ?? "" : ref.itemID
        async let trailers = hasTrailers ? remediaLocalTrailers(of: owner, user) : []
        async let themes = remediaThemeVideos(of: ref.itemID, user)
        let clips = await RemediaHeroClip.ordered(trailers: trailers, themes: themes, providerID: id,
                                                excluding: [ref.itemID, owner])
        // A list cut short by a cancelled lookup reads as empty above: it is no answer, and must not
        // be taken for a title with no clips.
        try Task.checkCancellation()
        return clips
    }

    private func remediaLocalTrailers(of itemID: String, _ user: [URLQueryItem]) async -> [JFItem] {
        guard !itemID.isEmpty else { return [] }
        return (try? await client.get("Items/\(itemID)/LocalTrailers", user)) ?? []
    }

    private func remediaThemeVideos(of itemID: String, _ user: [URLQueryItem]) async -> [JFItem] {
        let result: JFQueryResult? = try? await client.get(
            "Items/\(itemID)/ThemeVideos", user + [URLQueryItem(name: "inheritFromParent", value: "true")]
        )
        return result?.items ?? []
    }

    /// Where a clip plays from: its own file on the server, as it is, or nil when the server would
    /// have to convert it, or Apple's player would show no picture for it. Asked as a theme video is
    /// (`themeVideoURL(for:)`): conversion switched off, no play session, no playback report, and
    /// nothing to clean up afterwards.
    func remediaHeroURL(for clip: RemediaHeroClip) async throws -> URL? {
        guard clip.ref.providerID == id else { return nil }
        try Task.checkCancellation()
        let response: JFPlaybackInfoResponse = try await client.post(
            "Items/\(clip.ref.itemID)/PlaybackInfo", body: JFPlaybackInfoRequest.themeVideo(userId: userID)
        )
        guard let source = response.mediaSources?.first(where: { $0.supportsDirectPlay == true && Self.remediaShows($0) })
        else { return nil }
        return JellyfinMediaMapper.mediaSource(
            source, itemID: clip.ref.itemID, playSessionID: nil, baseURL: client.baseURL, token: client.token ?? ""
        ).streamURL
    }

    /// Whether Apple's player, which a top picture plays its clips in, shows a source's picture. It
    /// shows none for HEVC under another sample entry than hvc1 (Dolby Vision's dvh1), and the server
    /// offers such a file as it is all the same: its answer does not look at the tag (measured on
    /// 12.4.0, and seen in the simulator with an hev1 file). A picture with no tag is tried.
    private static func remediaShows(_ source: JFMediaSource) -> Bool {
        !(source.mediaStreams ?? []).contains { stream in
            stream.type == "Video" && stream.codec?.lowercased() == "hevc"
                && !["hvc1", "dvh1", ""].contains(stream.codecTag?.lowercased() ?? "")
        }
    }
}

/// What a title's clips play, and for how long, wherever they play: a top picture, or behind the
/// title's own page. The players that follow it are each app's own.
nonisolated enum RemediaClipPlan {
    /// How long a title is rested on before its server is asked anything. Behind a title's own page,
    /// how long the page is open before its trailer plays.
    static let rest: Duration = .seconds(3)
    /// Where a trailer gives way: a trailer here is kept very short, under a minute.
    static let cut: TimeInterval = 45

    /// A clip to play, where it plays from, and the title's theme videos after it.
    typealias Found = (clip: RemediaHeroClip, url: URL, later: [RemediaHeroClip])

    /// A title's clips in the order they play. Behind a title's own page its trailers come first and
    /// its theme videos after them in an order picked for the visit; a top picture plays them as listed.
    @MainActor
    static func order(_ clips: [RemediaHeroClip], onTitlePage: Bool,
                      shuffled: @MainActor ([RemediaHeroClip]) -> [RemediaHeroClip]) -> [RemediaHeroClip] {
        guard onTitlePage else { return clips }
        return clips.filter { $0.kind == .trailer } + shuffled(clips.filter { $0.kind == .theme })
    }

    /// Where a clip gives way: a trailer at `cut`, a theme video at its own end. Never an end time on
    /// the player's item: past a file's own end that holds its last frame.
    static func end(of clip: RemediaHeroClip?, cut: TimeInterval) -> TimeInterval {
        clip?.kind == .trailer ? cut : .infinity
    }

    /// The first of `clips` its server can play as the file is, with the theme videos after it. One
    /// trailer plays, first, and then the theme videos: a title's other trailers only stand in for
    /// one that cannot play as the file is.
    @MainActor
    static func playable(_ clips: [RemediaHeroClip],
                         address: @MainActor @Sendable (RemediaHeroClip) async throws -> URL?) async -> Found? {
        for (index, clip) in clips.enumerated() where !Task.isCancelled {
            if let url = try? await address(clip) { return (clip, url, clips[(index + 1)...].filter { $0.kind == .theme }) }
        }
        return nil
    }
}
