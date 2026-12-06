// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// What a title's page shows and offers, as plain rules the views read.
enum VisionDetailRules {
    /// The Cast & Crew rail: the cast before the crew (directors, then the writers who did not
    /// direct), twelve people at most with four places kept for the crew.
    static func credits(of detail: MediaItemDetail) -> (cast: [MediaPerson], crew: [MediaPerson]) {
        let directed = Set(detail.directors.map(\.id))
        let crew = detail.directors + detail.writers.filter { !directed.contains($0.id) }
        return RemediaCastAndCrew.limit(cast: detail.cast, crew: crew)
    }

    /// The buttons under a title. Play and Watched stay on the row; the rest go behind More.
    enum Action: Hashable {
        case play, watched
        case shuffle, watchFromBeginning, favorite, versions, addToPlaylist, exploreRelated, requestMoreSeasons, goToShow, goToSeason
    }

    struct Actions: Equatable {
        var shown: [Action] = []
        var more: [Action] = []
    }

    struct Facts {
        var kind: MediaKind
        var canPlay: Bool
        var isMetadataOnly = false
        var inProgress = false
        var canFavorite = false
        var supportsPlaylists = false
        /// Several files that are not named cuts: the plain list of versions.
        var hasPlainVersions = false
        /// Seerr can still be asked for a season of a show the library has in part.
        var canRequestMore = false
        var hasShow = false
        var hasSeason = false
    }

    static func actions(_ facts: Facts) -> Actions {
        var result = Actions()
        if facts.isMetadataOnly { return result }
        if facts.canPlay, facts.kind != .collection { result.shown.append(.play) }
        if facts.kind == .movie || facts.kind == .episode || facts.kind == .show || facts.kind == .season { result.shown.append(.watched) }
        // A show shuffles every episode, first of what goes behind More, as on the Apple TV.
        if facts.canPlay, facts.kind == .show { result.more.append(.shuffle) }
        if facts.canPlay, facts.inProgress { result.more.append(.watchFromBeginning) }
        if facts.canPlay, facts.hasPlainVersions { result.more.append(.versions) }
        if facts.canFavorite { result.more.append(.favorite) }
        if facts.supportsPlaylists { result.more.append(.addToPlaylist) }
        if facts.kind == .movie || facts.kind == .show { result.more.append(.exploreRelated) }
        if facts.canRequestMore { result.more.append(.requestMoreSeasons) }
        if facts.hasShow { result.more.append(.goToShow) }
        if facts.hasSeason { result.more.append(.goToSeason) }
        return result
    }

    /// Five episode cards across, 16:9, over a page `width` wide.
    static let episodesAcross = 5

    static func episodeCardWidth(pageWidth: CGFloat, margin: CGFloat, gap: CGFloat) -> CGFloat {
        cardWidth(across: episodesAcross, pageWidth: pageWidth, margin: margin, gap: gap)
    }

    /// A card's width when `across` of them fill a page `pageWidth` wide.
    static func cardWidth(across: Int, pageWidth: CGFloat, margin: CGFloat, gap: CGFloat) -> CGFloat {
        max(180, (pageWidth - 2 * margin - gap * CGFloat(across - 1)) / CGFloat(across))
    }

    // MARK: - Trailers and extras

    /// Trailers four across, as the Apple TV's rows of them.
    static let extrasAcross = 4

    /// What marks a trailer that opens YouTube instead of playing a file.
    static let youTubePrefix = "youtube:"

    /// The Trailers row and the Extras row, as the Apple TV's page splits a title's extras
    /// (`BelowFoldContentLoader.extraTiles`): trailers in the server's order, then its YouTube
    /// trailer where the title has no trailer of its own; the other extras in the server's order.
    /// `more` (a show's chosen season's) joins the title's own; an extra with no picture takes
    /// `fallbackArt`.
    static func extraRows(of detail: MediaItemDetail?, adding more: [MediaItemDetail.Extra] = [], fallbackArt: URL?)
        -> (trailers: [MediaItemDetail.Extra], extras: [MediaItemDetail.Extra]) {
        guard let detail else { return ([], []) }
        let all = detail.adding(extras: more).extras.map { extra in
            extra.thumbnailURL != nil ? extra : MediaItemDetail.Extra(
                id: extra.id, title: extra.title, thumbnailURL: fallbackArt, duration: extra.duration,
                playbackKey: extra.playbackKey, providerID: extra.providerID, subtype: extra.subtype)
        }
        var trailers = all.filter(\.isTrailer)
        if let youTube = detail.youTubeTrailerID {
            trailers.append(MediaItemDetail.Extra(
                id: youTubePrefix + youTube, title: ExtraSubtype.trailer.displayName, thumbnailURL: fallbackArt,
                duration: nil, playbackKey: nil, providerID: detail.item.ref.providerID, subtype: .trailer))
        }
        return (trailers, all.filter { !$0.isTrailer })
    }

    /// The YouTube video a trailer opens, nil for one that plays a file.
    static func youTubeID(of extra: MediaItemDetail.Extra) -> String? {
        extra.id.hasPrefix(youTubePrefix) ? String(extra.id.dropFirst(youTubePrefix.count)) : nil
    }

    /// What an extra's tile says of its length: "1m", "2m 30s", "45s", or "YouTube".
    static func extraTime(_ extra: MediaItemDetail.Extra) -> String? {
        if youTubeID(of: extra) != nil { return "YouTube" }
        guard let seconds = extra.duration else { return nil }
        let total = Int(seconds.rounded())
        let m = total / 60, s = total % 60
        if m == 0 { return String(localized: "\(s)s") }
        return s == 0 ? String(localized: "\(m)m") : String(localized: "\(m)m \(s)s")
    }

    /// The episode marked as next: the one in progress, else the first unwatched after the last
    /// watched; nil when every episode is watched.
    static func nextEpisode(in episodes: [MediaItem]) -> MediaItemRef? {
        let points = RemediaSeasonProgress.points(for: episodes)
        return zip(episodes, points).first { $0.1.isNext }?.0.ref
    }
}

/// Whether Seerr's Request is offered, and in what form.
enum VisionSeerrOffer {
    /// Request on a title the library lacks: only while Seerr is connected and the account may ask.
    static func request(for item: MediaItem, connected: Bool, mayRequest: Bool) -> Bool {
        item.isMetadataOnly && connected && mayRequest
    }

    /// Request More Seasons… under More, for a show the library has in part.
    static func moreSeasons(for item: MediaItem, connected: Bool, mayRequest: Bool, open: [Int]) -> Bool {
        item.kind == .show && !item.isMetadataOnly && connected && mayRequest && !open.isEmpty
    }

    /// Choose Seasons… under the question: only where Seerr takes a partial request and more than
    /// one season is left to ask for.
    static func choosesSeasons(partialRequests: Bool, open: [Int]) -> Bool {
        partialRequests && open.count > 1
    }

    /// A Seerr title standing for a show of the library, so Seerr can be asked about its seasons.
    static func seerrItem(for show: MediaItem) -> MediaItem? {
        guard let tmdb = show.externalIDs?["tmdb"].flatMap({ Int($0) }) else { return nil }
        return MediaItem(
            ref: MediaItemRef(providerID: RemediaSeerrRows.providerID, itemID: TMDBMediaMapper.encodeItemID(tmdbId: tmdb, type: .tv)),
            kind: .show, title: show.title, sortTitle: nil, overview: nil, year: show.year, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil, grandparentArtwork: nil)
    }
}

extension VisionDetailRules {
    /// What Play starts for a film in named cuts: the chosen cut, from its own point where the
    /// server keeps one for each version, else from the film's own point.
    static func playStart(cuts: RemediaCuts, fromBeginning: Bool) -> RemediaCuts.Start {
        guard cuts.keepsPoints else {
            return RemediaCuts.Start(sourceID: cuts.chosen.id, fromBeginning: fromBeginning, offset: nil)
        }
        return RemediaCuts.start(of: cuts.chosen, fromBeginning: fromBeginning)
    }

    /// "Theatrical · 1h 57m": the cut's name and its own running time.
    static func cutLine(_ version: RemediaCuts.Version) -> String {
        // The app's own time words, as a running time reads everywhere else.
        let time = version.runtime.flatMap { RemediaCollection.duration($0) }
        return [version.name, time].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
