// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  TitleMetadata.swift
//  Remedia
//
//  Extended for video content (movies, TV shows, episodes)
//  Original created by Bain Gurley on 4/29/24.
//

import Foundation

// MARK: - Cast & Crew Models

/// Actor/cast member with role information
nonisolated struct TitleRole: Codable, Identifiable, Sendable {
    var id: String { "\(tag ?? "unknown")-\(role ?? "unknown")-\(thumb ?? "")" }
    var tag: String?        // Actor name
    var role: String?       // Character name
    var thumb: String?      // Photo URL
    var tagKey: String?
    var filter: String?     // Origin-library filter, e.g. "actor=49"

    /// Numeric origin-library actor id parsed from `filter` ("actor=49" -> "49").
    var originActorId: String? {
        guard let filter, let eq = filter.firstIndex(of: "=") else { return nil }
        let v = String(filter[filter.index(after: eq)...])
        return v.isEmpty ? nil : v
    }
}

/// Director/Writer/Producer
nonisolated struct TitleCrewMember: Codable, Identifiable, Sendable {
    var id: String { "\(tag ?? "unknown")-\(thumb ?? "")" }
    var tag: String?
    var thumb: String?
    var tagKey: String?
    var filter: String?     // Origin-library filter, e.g. "director=49"

    /// Numeric origin-library tag id parsed from `filter` ("director=49" -> "49").
    var originTagId: String? {
        guard let filter, let eq = filter.firstIndex(of: "=") else { return nil }
        let v = String(filter[filter.index(after: eq)...])
        return v.isEmpty ? nil : v
    }
}

/// Generic tag model (genres, collections, etc.)
nonisolated struct TitleTag: Codable, Identifiable, Hashable, Sendable {
    var id: String { idString ?? tag ?? UUID().uuidString }
    var _id: Int?          // Collection/genre ID (decoded from "id")
    var tag: String?

    /// String version of the numeric ID for use with collection API
    var idString: String? {
        _id.map { String($0) }
    }

    enum CodingKeys: String, CodingKey {
        case _id = "id"
        case tag
    }
}

/// External ID reference (e.g. "tmdb://12345", "tvdb://67890", "imdb://tt1234567")
nonisolated struct TitleGuid: Codable, Sendable {
    var id: String?
}

/// A show's external IDs (any may be nil), used to resolve a TMDB id when no
/// `tmdb://` guid came with the title.
nonisolated struct ShowExternalIDs: Sendable, Equatable {
    var tmdb: Int?
    var tvdb: Int?
    var imdb: String?
}

/// Canonical categories for extras. Declaration order is render order.
nonisolated enum ExtraSubtype: Int, CaseIterable, Sendable, Comparable {
    case trailer
    case featurette
    case behindTheScenes
    case deletedScene
    case interview
    case scene
    case short
    case unknown

    static func from(subtype: String?, extraType: Int?) -> ExtraSubtype {
        switch subtype {
        case "trailer":          return .trailer
        case "featurette":       return .featurette
        case "behindTheScenes":  return .behindTheScenes
        case "deletedScene", "sceneOrSample": return .deletedScene
        case "interview":        return .interview
        case "scene":            return .scene
        case "short":            return .short
        default:
            if extraType == 1 { return .trailer }
            return .unknown
        }
    }

    var isTrailer: Bool { self == .trailer }

    var displayName: String {
        switch self {
        case .trailer:          return String(localized: "Trailer")
        case .featurette:       return String(localized: "Featurette")
        case .behindTheScenes:  return String(localized: "Behind the Scenes")
        case .deletedScene:     return String(localized: "Deleted Scene")
        case .interview:        return String(localized: "Interview")
        case .scene:            return String(localized: "Scene")
        case .short:            return String(localized: "Short")
        case .unknown:          return String(localized: "Extra")
        }
    }

    /// SF Symbol for the tile icon overlay.
    var glyphName: String {
        switch self {
        case .trailer:          return "film"
        case .featurette:       return "sparkles"
        case .behindTheScenes:  return "camera"
        case .deletedScene:     return "scissors"
        case .interview:        return "quote.bubble"
        case .scene:            return "play.rectangle"
        case .short:            return "tv"
        case .unknown:          return "play.rectangle"
        }
    }

    static func < (lhs: ExtraSubtype, rhs: ExtraSubtype) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - Marker Model

/// A media marker (intro, credits, commercial)
nonisolated struct TitleMarker: Codable, Identifiable, Sendable {
    var id: Int?
    var type: String?              // "intro", "credits", "commercial"
    var startTimeOffset: Int?      // Start time in milliseconds
    var endTimeOffset: Int?        // End time in milliseconds

    /// Start time in seconds
    var startTimeSeconds: TimeInterval {
        guard let start = startTimeOffset else { return 0 }
        return TimeInterval(start) / 1000.0
    }

    /// End time in seconds
    var endTimeSeconds: TimeInterval {
        guard let end = endTimeOffset else { return 0 }
        return TimeInterval(end) / 1000.0
    }

    /// Whether this is an intro marker
    var isIntro: Bool {
        type == "intro"
    }

    /// Whether this is a credits/outro marker
    var isCredits: Bool {
        type == "credits"
    }

    /// Whether this is a commercial marker
    var isCommercial: Bool {
        type == "commercial"
    }

    /// Whether this is a recap ("previously on…") marker.
    var isRecap: Bool {
        type == "recap"
    }
}

// MARK: - Main Metadata Model

/// Media item metadata (movie, show, season, episode)
nonisolated struct TitleMetadata: Codable, Identifiable, Hashable, Sendable {
    var id: String {
        let key = ratingKey ?? UUID().uuidString
        return serverID.map { "\($0)/\(key)" } ?? key
    }

    var serverID: String?

    // MARK: - Core Identifiers
    var ratingKey: String?
    var key: String?
    var guid: String?
    var type: String?             // "movie", "show", "season", "episode"
    /// A playlist row's own id, unique per row even when a title repeats.
    var playlistItemID: Int? = nil

    // MARK: - Display Info
    var title: String?
    var originalTitle: String?
    var editionTitle: String?     // Movie edition, e.g. "Director's Cut"
    var studio: String?
    var contentRating: String?    // "PG-13", "TV-MA", or country-prefixed "uk/12A"
    var summary: String?
    var tagline: String?
    var year: Int?

    // MARK: - Ratings
    var rating: Double?
    var audienceRating: Double?
    var ratingImage: String?
    var audienceRatingImage: String?

    // MARK: - Artwork
    var thumb: String?
    var art: String?
    var banner: String?
    var Genre: [TitleTag]?
    var Guid: [TitleGuid]?  // External IDs (tmdb://, tvdb://, imdb://)
    var Collection: [TitleTag]?
    var Country: [TitleTag]?  // Region of origin (often present on movies)

    // MARK: - Timing
    var duration: Int?            // Milliseconds
    var originallyAvailableAt: String?
    var addedAt: Int?
    var updatedAt: Int?

    // MARK: - Library Context
    var librarySectionTitle: String?
    var librarySectionID: Int?
    var librarySectionKey: String?

    // MARK: - Parent Info (for episodes -> season)
    var parentRatingKey: String?
    var parentGuid: String?
    var parentKey: String?
    var parentTitle: String?
    var parentIndex: Int?         // Season number
    var parentThumb: String?

    // MARK: - Grandparent Info (for episodes -> show)
    var grandparentRatingKey: String?
    var grandparentGuid: String?
    var grandparentKey: String?
    var grandparentTitle: String?
    var grandparentThumb: String?
    var grandparentArt: String?
    var grandparentTheme: String?

    // MARK: - Episode/Season Specific
    var index: Int?               // Episode number in season
    var leafCount: Int?           // Total episodes (for shows/seasons)
    var viewedLeafCount: Int?     // Watched episodes
    var childCount: Int?          // Number of seasons (for shows)

    // MARK: - Watch Status
    var viewCount: Int?
    var viewOffset: Int?          // Resume position in milliseconds
    var lastViewedAt: Int?
    var skipCount: Int?

    // MARK: - User Rating
    var userRating: Double?
    var lastRatedAt: Int?

    // MARK: - Media Files
    var Media: [TitleMedia]?

    // MARK: - Cast & Crew
    var Role: [TitleRole]?
    var Director: [TitleCrewMember]?
    var Writer: [TitleCrewMember]?

    // MARK: - Markers (Intro, Credits, etc.)
    var Marker: [TitleMarker]?

    // MARK: - Chapters
    var Chapter: [TitleChapter]?

    // MARK: - Additional Metadata
    var hasPremiumPrimaryExtra: String?
    var primaryExtraKey: String?

    // MARK: - Hashable
    func hash(into hasher: inout Hasher) {
        hasher.combine(ratingKey)
        hasher.combine(serverID)
    }

    static func == (lhs: TitleMetadata, rhs: TitleMetadata) -> Bool {
        lhs.ratingKey == rhs.ratingKey && lhs.serverID == rhs.serverID
    }

    // MARK: - Convenience Init for Previews/Testing

    init(
        ratingKey: String? = nil,
        key: String? = nil,
        guid: String? = nil,
        type: String? = nil,
        title: String? = nil,
        originalTitle: String? = nil,
        studio: String? = nil,
        contentRating: String? = nil,
        summary: String? = nil,
        tagline: String? = nil,
        year: Int? = nil,
        rating: Double? = nil,
        audienceRating: Double? = nil,
        ratingImage: String? = nil,
        audienceRatingImage: String? = nil,
        thumb: String? = nil,
        art: String? = nil,
        banner: String? = nil,
        Genre: [TitleTag]? = nil,
        Collection: [TitleTag]? = nil,
        duration: Int? = nil,
        originallyAvailableAt: String? = nil,
        addedAt: Int? = nil,
        updatedAt: Int? = nil,
        librarySectionTitle: String? = nil,
        librarySectionID: Int? = nil,
        librarySectionKey: String? = nil,
        parentRatingKey: String? = nil,
        parentGuid: String? = nil,
        parentKey: String? = nil,
        parentTitle: String? = nil,
        parentIndex: Int? = nil,
        parentThumb: String? = nil,
        grandparentRatingKey: String? = nil,
        grandparentGuid: String? = nil,
        grandparentKey: String? = nil,
        grandparentTitle: String? = nil,
        grandparentThumb: String? = nil,
        grandparentArt: String? = nil,
        grandparentTheme: String? = nil,
        index: Int? = nil,
        leafCount: Int? = nil,
        viewedLeafCount: Int? = nil,
        childCount: Int? = nil,
        viewCount: Int? = nil,
        viewOffset: Int? = nil,
        lastViewedAt: Int? = nil,
        skipCount: Int? = nil,
        userRating: Double? = nil,
        lastRatedAt: Int? = nil,
        Media: [TitleMedia]? = nil,
        Role: [TitleRole]? = nil,
        Director: [TitleCrewMember]? = nil,
        Writer: [TitleCrewMember]? = nil,
        Marker: [TitleMarker]? = nil,
        hasPremiumPrimaryExtra: String? = nil,
        primaryExtraKey: String? = nil
    ) {
        self.ratingKey = ratingKey
        self.key = key
        self.guid = guid
        self.type = type
        self.title = title
        self.originalTitle = originalTitle
        self.studio = studio
        self.contentRating = contentRating
        self.summary = summary
        self.tagline = tagline
        self.year = year
        self.rating = rating
        self.audienceRating = audienceRating
        self.ratingImage = ratingImage
        self.audienceRatingImage = audienceRatingImage
        self.thumb = thumb
        self.art = art
        self.banner = banner
        self.Genre = Genre
        self.Collection = Collection
        self.duration = duration
        self.originallyAvailableAt = originallyAvailableAt
        self.addedAt = addedAt
        self.updatedAt = updatedAt
        self.librarySectionTitle = librarySectionTitle
        self.librarySectionID = librarySectionID
        self.librarySectionKey = librarySectionKey
        self.parentRatingKey = parentRatingKey
        self.parentGuid = parentGuid
        self.parentKey = parentKey
        self.parentTitle = parentTitle
        self.parentIndex = parentIndex
        self.parentThumb = parentThumb
        self.grandparentRatingKey = grandparentRatingKey
        self.grandparentGuid = grandparentGuid
        self.grandparentKey = grandparentKey
        self.grandparentTitle = grandparentTitle
        self.grandparentThumb = grandparentThumb
        self.grandparentArt = grandparentArt
        self.grandparentTheme = grandparentTheme
        self.index = index
        self.leafCount = leafCount
        self.viewedLeafCount = viewedLeafCount
        self.childCount = childCount
        self.viewCount = viewCount
        self.viewOffset = viewOffset
        self.lastViewedAt = lastViewedAt
        self.skipCount = skipCount
        self.userRating = userRating
        self.lastRatedAt = lastRatedAt
        self.Media = Media
        self.Role = Role
        self.Director = Director
        self.Writer = Writer
        self.Marker = Marker
        self.hasPremiumPrimaryExtra = hasPremiumPrimaryExtra
        self.primaryExtraKey = primaryExtraKey
    }
}

// MARK: - Computed Properties

nonisolated extension TitleMetadata {
    /// Best-effort extraction of TMDB ID from the guid or Guid array
    var tmdbId: Int? {
        // Try primary guid first
        if let guid, let id = TitleMetadata.extractTmdbId(from: guid) {
            return id
        }
        // Fall back to the Guid array of external IDs ("tmdb://12345")
        if let guids = Guid {
            for g in guids {
                if let gid = g.id, let id = TitleMetadata.extractTmdbId(from: gid) {
                    return id
                }
            }
        }
        return nil
    }

    /// TMDB ID for the parent show (extracts from grandparentGuid for episodes)
    var showTmdbId: Int? {
        guard let guid = grandparentGuid else { return nil }
        return TitleMetadata.extractTmdbId(from: guid)
    }

    /// TMDB ID for the related show when the item is a season or episode.
    var parentShowTmdbId: Int? {
        switch type {
        case "episode":
            return grandparentGuid.flatMap(TitleMetadata.extractTmdbId)
        case "season":
            return parentGuid.flatMap(TitleMetadata.extractTmdbId)
        default:
            return nil
        }
    }

    /// Preferred show/series title for hero branding.
    var seriesTitleForDisplay: String? {
        switch type {
        case "episode":
            return grandparentTitle ?? title
        case "season":
            return parentTitle ?? grandparentTitle ?? title
        default:
            return title
        }
    }

    /// Season label for UI that needs to keep season context while borrowing show branding.
    var seasonDisplayTitle: String? {
        guard type == "season" else { return nil }

        if let title, !title.isEmpty {
            return title
        }

        guard let index else { return nil }
        return index == 0 ? String(localized: "Specials") : String(localized: "Season \(index)")
    }

    /// Extract a TMDB ID from a guid string (e.g. "tmdb://12345")
    nonisolated static func extractTmdbId(from guid: String) -> Int? {
        extractExternalId(from: guid, prefixes: ["tmdb://", "themoviedb://"])
    }

    /// Extract a TVDB numeric ID from a guid string (e.g. "tvdb://409104").
    nonisolated static func extractTvdbId(from guid: String) -> Int? {
        extractExternalId(from: guid, prefixes: ["tvdb://", "thetvdb://"])
    }

    /// Extract an IMDB ID (e.g. "tt31510819") from a guid string. IMDB ids
    /// are alphanumeric ("tt" + digits), so this can't reuse the numeric
    /// `extractExternalId`.
    nonisolated static func extractImdbId(from guid: String) -> String? {
        let lower = guid.lowercased()
        guard lower.contains("imdb://") else { return nil }
        let remainder = lower.components(separatedBy: "imdb://").dropFirst().first ?? ""
        guard let token = remainder.split(whereSeparator: { $0 == "?" || $0 == "&" || $0 == "/" }).first,
              token.hasPrefix("tt"), token.count > 2 else { return nil }
        return String(token)
    }

    /// For an episode, the show's external IDs, read only from the grandparent and
    /// parent guid strings: the item's own `Guid` array holds episode ids.
    var showExternalIDs: ShowExternalIDs {
        var tmdb: Int?
        var tvdb: Int?
        var imdb: String?
        for g in [grandparentGuid, parentGuid].compactMap({ $0 }) {
            if tmdb == nil { tmdb = TitleMetadata.extractTmdbId(from: g) }
            if tvdb == nil { tvdb = TitleMetadata.extractTvdbId(from: g) }
            if imdb == nil { imdb = TitleMetadata.extractImdbId(from: g) }
        }
        return ShowExternalIDs(tmdb: tmdb, tvdb: tvdb, imdb: imdb)
    }

    /// Extract a numeric ID from a guid string matching any of the given prefixes
    nonisolated static func extractExternalId(from guid: String, prefixes: [String]) -> Int? {
        let lower = guid.lowercased()
        for prefix in prefixes {
            if lower.contains(prefix) {
                let parts = lower.components(separatedBy: prefix)
                guard parts.count > 1 else { continue }
                let remainder = parts[1]
                if let idPart = remainder.split(whereSeparator: { $0 == "?" || $0 == "&" || $0 == "/" }).first,
                   let id = Int(idPart) {
                    return id
                }
            }
        }
        return nil
    }

    /// Normalized TMDB media type for the item
    var tmdbMediaType: TMDBMediaType {
        if type == "show" || type == "episode" {
            return .tv
        }
        return .movie
    }

    /// Lowercased genre tags
    var genreTags: [String] {
        Genre?.compactMap { $0.tag?.lowercased() } ?? []
    }

    /// Lowercased cast names
    var castNames: [String] {
        Role?.compactMap { $0.tag?.lowercased() } ?? []
    }

    /// Lowercased directors
    var directorNames: [String] {
        Director?.compactMap { $0.tag?.lowercased() } ?? []
    }

    /// Duration formatted as "Xh Ym" or "Ym"
    var durationFormatted: String? {
        guard let durationMs = duration else { return nil }
        let totalMinutes = durationMs / 1000 / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }

    /// Resume position formatted
    var viewOffsetFormatted: String? {
        guard let offset = viewOffset else { return nil }
        let totalMinutes = offset / 1000 / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }

    /// Remaining time formatted (duration - viewOffset)
    var remainingTimeFormatted: String? {
        guard let offset = viewOffset, let total = duration, total > offset else { return nil }
        let remainingMs = total - offset
        let totalMinutes = remainingMs / 1000 / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }

    /// Progress as percentage (0.0 - 1.0). Both fields are milliseconds here;
    /// the shared policy works in seconds, and the ratio is unit-agnostic.
    var watchProgress: Double? {
        WatchProgressPolicy.progress(offsetSeconds: TimeInterval(viewOffset ?? 0),
                                     runtimeSeconds: duration.map(TimeInterval.init))
    }

    /// Check if item has been partially watched (has active playback progress)
    var isInProgress: Bool {
        WatchProgressPolicy.hasResumePoint(offsetSeconds: TimeInterval(viewOffset ?? 0),
                                          runtimeSeconds: duration.map(TimeInterval.init))
    }

    /// Format a viewOffset (ms) for the resume prompt: H:MM:SS when ≥ 1 hour,
    /// M:SS otherwise, matching Infuse's "Resume from …" wording.
    static func formatResumeTime(_ viewOffsetMs: Int) -> String {
        let totalSeconds = max(0, viewOffsetMs) / 1000
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// Check if item should show as "watched" (completed, no active re-watch in progress)
    /// - Shows/Seasons: all episodes must be watched (viewedLeafCount >= leafCount)
    /// - Movies/Episodes: viewCount > 0 and not currently in progress
    var isWatched: Bool {
        // For shows and seasons, check if all episodes are watched
        if type == "show" || type == "season" {
            guard let total = leafCount, let watched = viewedLeafCount, total > 0 else {
                return false
            }
            return watched >= total
        }

        // For movies and episodes, use viewCount logic
        // If currently in progress (re-watching), don't show as watched
        if isInProgress {
            return false
        }
        // Show as watched if progress >= 90% or has been watched before
        if let progress = watchProgress, progress >= 0.9 {
            return true
        }
        return (viewCount ?? 0) > 0
    }

    /// Episode string (e.g., "S01E05")
    var episodeString: String? {
        guard type == "episode" else { return nil }
        let season = parentIndex ?? 0
        let episode = index ?? 0
        return String(format: "S%02dE%02d", season, episode)
    }

    /// Full episode title (e.g., "S01E05 - Episode Title")
    var fullEpisodeTitle: String? {
        guard let epString = episodeString, let title = title else { return nil }
        return "\(epString) - \(title)"
    }

    /// Best thumbnail URL (falls back through parent/grandparent)
    var bestThumb: String? {
        thumb ?? parentThumb ?? grandparentThumb
    }

    /// Best art URL (falls back through parent/grandparent)
    var bestArt: String? {
        art ?? grandparentArt
    }

    /// Media type for display
    var mediaTypeDisplay: String {
        switch type {
        case "movie": return String(localized: "Movie")
        case "show": return String(localized: "TV Show")
        case "season": return String(localized: "Season")
        case "episode": return String(localized: "Episode")
        default: return type?.capitalized ?? String(localized: "Unknown")
        }
    }

    /// First media file's streaming key
    var streamKey: String? {
        Media?.first?.Part?.first?.key
    }

    /// Video resolution display (e.g., "4K", "1080p", "720p")
    var videoQualityDisplay: String? {
        guard let resolution = Media?.first?.videoResolution else { return nil }
        switch resolution.lowercased() {
        case "4k", "2160": return "4K"
        case "1080": return "1080p"
        case "720": return "720p"
        case "480", "sd": return "SD"
        default: return resolution.uppercased()
        }
    }

    /// HDR format display (e.g., "Dolby Vision", "HDR10", nil if SDR)
    var hdrFormatDisplay: String? {
        let videoStreams = Media?.first?.Part?.first?.Stream?.filter { $0.isVideo } ?? []
        if videoStreams.contains(where: { $0.isDolbyVision }) {
            return "Dolby Vision"
        } else if videoStreams.contains(where: { $0.isHDR }) {
            return "HDR"
        }
        return nil
    }

    /// Whether this content has Dolby Vision
    var hasDolbyVision: Bool {
        let videoStreams = Media?.first?.Part?.first?.Stream?.filter { $0.isVideo } ?? []
        return videoStreams.contains(where: { $0.isDolbyVision })
    }

    /// Whether this content has any HDR format (HDR10, HDR10+, HLG, or Dolby Vision)
    var hasHDR: Bool {
        if hasDolbyVision { return true }
        let videoStreams = Media?.first?.Part?.first?.Stream?.filter { $0.isVideo } ?? []
        return videoStreams.contains(where: { $0.isHDR })
    }

    /// Primary video stream (first video stream from first media/part)
    /// Used for display criteria configuration (HDR/frame rate matching)
    var primaryVideoStream: TitleStream? {
        Media?.first?.Part?.first?.Stream?.first(where: { $0.isVideo })
    }

    /// Audio format display (e.g., "Atmos", "5.1", "Stereo")
    var audioFormatDisplay: String? {
        guard let media = Media?.first else { return nil }
        let channels = media.audioChannels ?? 2
        let codec = media.audioCodec?.lowercased() ?? ""

        // Get primary audio stream for additional metadata (title, profile)
        let audioStream = media.Part?.first?.Stream?.first(where: { $0.isAudio && ($0.default == true || $0.selected == true) })
            ?? media.Part?.first?.Stream?.first(where: { $0.isAudio })

        let streamTitle = (audioStream?.title ?? "").lowercased()
        let streamDisplayTitle = (audioStream?.displayTitle ?? "").lowercased()
        let streamProfile = (audioStream?.profile ?? "").lowercased()

        // Check for explicit Atmos indicator in stream metadata
        let hasAtmosIndicator = streamTitle.contains("atmos") ||
                                streamDisplayTitle.contains("atmos") ||
                                streamProfile.contains("atmos")

        // Check for DTS:X indicators
        let hasDTSXIndicator = streamTitle.contains("dts:x") ||
                               streamTitle.contains("dts-x") ||
                               streamDisplayTitle.contains("dts:x") ||
                               streamDisplayTitle.contains("dts-x")

        // Check for 7.1 in title when the server reports fewer channels (Atmos with 5.1 bed)
        let has71InTitle = streamTitle.contains("7.1") || streamDisplayTitle.contains("7.1")

        if hasAtmosIndicator {
            return "Atmos"
        }

        if hasDTSXIndicator {
            return "DTS:X"
        }

        // If title says 7.1 but the server reports 6 channels, trust the title
        if has71InTitle && channels < 8 {
            if codec == "eac3" {
                return "DDP 7.1"
            } else if codec.contains("truehd") {
                return "TrueHD 7.1"
            } else if codec.contains("dts") {
                return "DTS 7.1"
            }
            return "7.1"
        }

        // Fall back to channel-based detection
        if channels >= 8 {
            if codec.contains("truehd") || codec.contains("atmos") {
                return "Atmos"
            } else if codec.contains("dts") {
                return "DTS:X"
            }
            return "7.1"
        } else if channels >= 6 {
            if codec.contains("truehd") {
                return "TrueHD 5.1"
            } else if codec.contains("dts") && codec.contains("hd") {
                return "DTS-HD 5.1"
            }
            return "5.1"
        } else if channels >= 2 {
            return String(localized: "Stereo")
        } else {
            return String(localized: "Mono")
        }
    }

    // MARK: - Cast & Crew Helpers

    /// All cast members
    var cast: [TitleRole] {
        Role ?? []
    }

    /// Primary director name
    var primaryDirector: String? {
        Director?.first?.tag
    }

    /// Primary writer name
    var primaryWriter: String? {
        Writer?.first?.tag
    }

    // MARK: - Marker Helpers

    /// Intro marker if available
    var introMarker: TitleMarker? {
        Marker?.first { $0.isIntro }
    }

    /// Credits/outro markers if available (can have multiple, e.g., mid-credits and post-credits)
    var creditsMarkers: [TitleMarker] {
        Marker?.filter { $0.isCredits } ?? []
    }

    /// Commercial markers if available
    var commercialMarkers: [TitleMarker] {
        Marker?.filter { $0.isCommercial } ?? []
    }

    /// Recap markers if available
    var recapMarkers: [TitleMarker] {
        Marker?.filter { $0.isRecap } ?? []
    }

    /// All markers
    var allMarkers: [TitleMarker] {
        Marker ?? []
    }
}


nonisolated extension TitleMetadata {
    /// `contentRating` for display: a rating with an ISO country prefix
    /// ("uk/12A") shows what follows the first slash. Germany's read as the
    /// Apple TV app shows them, in German whatever the app's language.
    /// The raw value stays in `contentRating`.
    var displayContentRating: String? {
        Self.displayContentRating(contentRating)
    }

    static func displayContentRating(_ raw: String?) -> String? {
        guard let raw else { return nil }
        guard let slash = raw.firstIndex(of: "/") else { return raw }
        let stripped = raw[raw.index(after: slash)...].trimmingCharacters(in: .whitespaces)
        if raw.lowercased().hasPrefix("de/"), Int(stripped) != nil { return "ab \(stripped) Jahren" }
        return stripped.isEmpty ? raw : stripped
    }
}
