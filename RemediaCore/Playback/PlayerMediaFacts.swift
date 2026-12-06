// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

/// How a Dolby Vision source reaches the screen, for the Details tab.
enum DolbyVisionPlayback: String, Equatable {
    case convertedTo81 = "Profile 8.1 (converted)"
    case convertedTo81Unconfirmed = "Profile 8.1 (converted), TV not confirmed"
    case dolbyVision = "Dolby Vision"
    case dolbyVisionUnconfirmed = "Dolby Vision, TV not confirmed"
    case hdr10BaseLayer = "HDR10 Base Layer"
    case sdr = "SDR"

    /// Display text; rawValue stays the stable English.
    var title: String {
        switch self {
        case .convertedTo81: String(localized: "Profile 8.1 (converted)")
        case .convertedTo81Unconfirmed: String(localized: "Profile 8.1 (converted), TV not confirmed")
        case .dolbyVision: "Dolby Vision"
        case .dolbyVisionUnconfirmed: String(localized: "Dolby Vision, TV not confirmed")
        case .hdr10BaseLayer: String(localized: "HDR10 Base Layer")
        case .sdr: "SDR"
        }
    }

    /// The engine reads SDR until it proves the panel is in HDR, which a TV already in HDR may never
    /// prove, so Dolby Vision sent to a Dolby Vision TV is "not confirmed", never SDR.
    init?(sourceProfile: Int?, convertedTo81: Bool,
          presentsDolbyVision: Bool, presentsHDR: Bool, panelSupportsDolbyVision: Bool = false) {
        guard sourceProfile != nil else { return nil }
        if presentsDolbyVision {
            self = convertedTo81 ? .convertedTo81 : .dolbyVision
        } else if panelSupportsDolbyVision {
            self = convertedTo81 ? .convertedTo81Unconfirmed : .dolbyVisionUnconfirmed
        } else {
            self = presentsHDR ? .hdr10BaseLayer : .sdr
        }
    }
}

/// A Profile 7 source's enhancement layer, for the Details tab.
enum DolbyVisionLayerType: String, Equatable {
    case full = "Full (FEL)"
    case minimal = "Minimal (MEL)"

    /// Display text; rawValue stays the stable English.
    var title: String {
        switch self {
        case .full: String(localized: "Full (FEL)")
        case .minimal: String(localized: "Minimal (MEL)")
        }
    }
}

/// Per-category delivery mode (Direct Play / Direct Stream / Transcode)
/// shown at the top of each section, so users can confirm playback status
/// without opening the server's dashboard.
struct StreamingModeInfo {
    enum Mode: String {
        case directPlay = "Direct Play"
        case directStream = "Direct Stream"
        case transcode = "Transcode"

        /// Display text; rawValue stays the stable English.
        var title: String {
            switch self {
            case .directPlay: String(localized: "Direct Play")
            case .directStream: String(localized: "Direct Stream")
            case .transcode: String(localized: "Transcode")
            }
        }
    }
    let video: Mode
    let audio: Mode
    let subtitles: Mode
}

// MARK: - PlayerMediaFacts

/// The player's Details facts for a title as the server describes it (video, audio, file), with
/// how each part reaches the screen: the Apple TV's Details pane and the Vision Pro's Details panel.
enum PlayerMediaFacts {
    struct Row: Equatable {
        var label: String?
        var value: String
    }

    struct Section: Equatable {
        var title: String
        var rows: [Row]
    }

    static func sections(metadata: TitleMetadata, modes: StreamingModeInfo,
                         dolbyVision: DolbyVisionPlayback? = nil,
                         enhancementLayer: DolbyVisionLayerType? = nil,
                         enhanceDialogue: String? = nil,
                         upscale: String? = nil) -> [Section] {
        let media = metadata.Media?.first
        let streams = media?.Part?.first?.Stream ?? []
        var sections: [Section] = []

        var video = [Row(label: String(localized: "Mode"), value: modes.video.title)]
        if let stream = streams.first(where: { $0.isVideo }) {
            if let title = stream.displayTitle ?? stream.extendedDisplayTitle {
                video.append(Row(label: String(localized: "Format"), value: title))
            }
            if stream.isDolbyVision {
                var profile = String(localized: "Profile \(stream.DOVIProfile ?? 0)")
                if let compat = stream.DOVIBLCompatID { profile += " (CompatID \(compat))" }
                video.append(Row(label: "Dolby Vision", value: profile))
                if let enhancementLayer { video.append(Row(label: String(localized: "Enhancement Layer"), value: enhancementLayer.title)) }
                if let dolbyVision { video.append(Row(label: String(localized: "Playing As"), value: dolbyVision.title)) }
            } else if stream.isHDR {
                video.append(Row(label: "HDR", value: "HDR10"))
            }
            let color = [stream.bitDepth.map { "\($0)-bit" }, stream.colorSpace].compactMap { $0 }
            if !color.isEmpty { video.append(Row(label: String(localized: "Color"), value: color.joined(separator: " · "))) }
        } else if let media {
            if let codec = media.videoCodec { video.append(Row(label: String(localized: "Codec"), value: codec.uppercased())) }
            if let resolution = media.videoResolution { video.append(Row(label: String(localized: "Resolution"), value: resolution)) }
        }
        if let media {
            if let width = media.width, let height = media.height {
                video.append(Row(label: String(localized: "Dimensions"), value: "\(width) × \(height)"))
            }
            if let frameRate = media.videoFrameRate { video.append(Row(label: String(localized: "Frame Rate"), value: frameRate)) }
            if let upscale { video.append(Row(label: String(localized: "Upscaling"), value: upscale)) }
            // The metadata carries kbps; the formatter takes bits/sec.
            if let bitrate = media.bitrate {
                video.append(Row(label: String(localized: "Bitrate"), value: PlayerInfoSheetStyle.bitrate(bitrate * 1000)))
            }
        }
        sections.append(Section(title: String(localized: "VIDEO"), rows: video))

        let audio = streams.filter { $0.isAudio }
        if !audio.isEmpty {
            var rows = [Row(label: String(localized: "Mode"), value: modes.audio.title)]
            if let enhanceDialogue { rows.append(Row(label: String(localized: "Enhance Dialogue"), value: enhanceDialogue)) }
            for (index, stream) in audio.enumerated() { rows.append(audioRow(stream, index: index)) }
            sections.append(Section(title: String(localized: "AUDIO"), rows: rows))
        }

        if let part = media?.Part?.first {
            var rows: [Row] = []
            if let path = part.file { rows.append(Row(label: String(localized: "Name"), value: (path as NSString).lastPathComponent)) }
            if let container = part.container ?? media?.container { rows.append(Row(label: String(localized: "Container"), value: container.uppercased())) }
            if let size = part.size { rows.append(Row(label: String(localized: "Size"), value: PlayerInfoSheetStyle.fileSize(Int64(size)))) }
            if let duration = metadata.duration ?? part.duration {
                rows.append(Row(label: String(localized: "Duration"), value: PlayerInfoSheetStyle.duration(duration)))
            }
            if !rows.isEmpty { sections.append(Section(title: Self.fileTitle, rows: rows)) }
        }
        return sections
    }

    /// The Info card's badges after its "Genre • runtime" line: the rating, 4K or HD, Dolby Vision
    /// or HDR, and CC.
    static func infoBadges(of meta: TitleMetadata, hasSubtitles: Bool) -> [String] {
        var badges: [String] = []
        if let rating = meta.displayContentRating { badges.append(rating) }
        // No SD badge: Apple's TV app has none.
        switch meta.Media?.first?.videoResolution?.lowercased() {
        case "4k", "2160": badges.append("4K")
        case "1080", "720": badges.append("HD")
        default: break
        }
        if meta.hasDolbyVision { badges.append("Dolby Vision") } else if meta.hasHDR { badges.append("HDR") }
        if hasSubtitles { badges.append("CC") }
        return badges
    }

    /// "English: TrueHD 7.1 Atmos · 4.5 Mbps": parsed fields only, never the track's title.
    static func audioRow(_ stream: TitleStream, index: Int) -> Row {
        let track = MediaTrack(from: stream)
        var parts = [stream.codec == nil ? nil : track.audioFormat, track.audioRole]
        if let bitrate = stream.bitrate, bitrate > 0 { parts.append(PlayerInfoSheetStyle.bitrate(bitrate * 1000)) }
        let value = parts.compactMap { $0 }.joined(separator: " · ")
        return Row(label: stream.language ?? String(localized: "Track \(index + 1)"),
                   value: value.isEmpty ? String(localized: "Unknown") : value)
    }

    /// Headers the pane also orders its columns by.
    static let fileTitle = String(localized: "FILE")
}

// MARK: - PlayerInfoSheetStyle

/// Value formatters for the player's info surfaces; the Apple TV's row builders extend it.
enum PlayerInfoSheetStyle {
    // MARK: - Formatting

    /// Whole seconds, clamped to never print negative.
    nonisolated static func bufferSeconds(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds.rounded()))
        return "\(whole)s"
    }

    nonisolated static func bitrate(_ bitrate: Int) -> String {
        if bitrate >= 1_000_000 {
            return String(format: "%.1f Mbps", Double(bitrate) / 1_000_000.0)
        } else if bitrate >= 1000 {
            return String(format: "%.0f kbps", Double(bitrate) / 1000.0)
        } else {
            return "\(bitrate) bps"
        }
    }

    nonisolated static func fileSize(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    nonisolated static func duration(_ milliseconds: Int) -> String {
        let totalSeconds = milliseconds / 1000
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%d:%02d", minutes, seconds)
        }
    }

    // MARK: - Advanced-tab formatters

    /// Megabits per second, one decimal, e.g. "12.3 Mbps".
    nonisolated static func mbps(_ value: Double) -> String {
        String(format: "%.1f Mbps", value)
    }

    /// Frames per second, whole number, e.g. "60 fps".
    nonisolated static func fps(_ value: Double) -> String {
        String(format: "%.0f fps", value)
    }

    /// Signed milliseconds, whole number, e.g. "+4 ms" / "-8 ms". A/V sync
    /// gap is a signed offset, so the sign carries meaning (lead vs. lag).
    nonisolated static func milliseconds(_ value: Double) -> String {
        String(format: "%+.0f ms", value)
    }
}

// MARK: - Delivery

extension StreamingModeInfo {
    /// Per-category delivery mode for the Details facts. Branches on the route: on the engine's
    /// (`onEngine`) nothing is Transcode; TrueHD and DTS-HD MA are Direct Stream because the
    /// engine re-encodes them to FLAC on device. `toAirPlay` is read only for the server's conversion.
    init(metadata: TitleMetadata, onEngine: Bool, toAirPlay: @autoclosure () -> Bool) {
        if onEngine {
            let audioCodec = metadata.Media?.first?.Part?.first?
                .Stream?.first(where: { $0.isAudio })?.codec
                ?? metadata.Media?.first?.audioCodec
            self.init(
                video: .directPlay,
                audio: AetherAudioDelivery.isReencoded(codec: audioCodec) ? .directStream : .directPlay,
                subtitles: .directPlay
            )
            return
        }
        self.init(
            video: Self.requiresVideoTranscode(metadata) ? .transcode : .directStream,
            audio: Self.conversionPassesAudio(of: metadata, toAirPlay: toAirPlay()) ? .directStream : .transcode,
            subtitles: .directPlay
        )
    }

    /// Whether the server's conversion can pass the audio through.
    /// DTS/TrueHD are converted. Multichannel AAC is converted when output is AirPlay stereo.
    static func conversionPassesAudio(of metadata: TitleMetadata, toAirPlay: @autoclosure () -> Bool) -> Bool {
        // Try stream-level codec first, fall back to media-level
        let audioCodec: String
        let channelCount: Int
        if let audioStream = metadata.Media?.first?.Part?.first?.Stream?.first(where: { $0.isAudio }),
           let streamCodec = audioStream.codec?.lowercased() {
            audioCodec = streamCodec
            channelCount = audioStream.channels ?? 2
        } else if let mediaCodec = metadata.Media?.first?.audioCodec?.lowercased() {
            audioCodec = mediaCodec
            channelCount = metadata.Media?.first?.audioChannels ?? 2
        } else {
            // Unknown codec - prefer safety and allow server to transcode
            return false
        }

        // DTS/TrueHD must always be transcoded
        guard ["aac", "ac3", "eac3"].contains(audioCodec) else {
            return false
        }

        // AC3/EAC3 (Dolby Digital) can always be direct streamed - HomePod supports these
        if audioCodec == "ac3" || audioCodec == "eac3" {
            return true
        }

        // For AAC, check if it's multichannel AND output is AirPlay (HomePod)
        // HomePod supports Dolby Digital surround but NOT multichannel AAC
        if audioCodec == "aac" && channelCount > 2 {
            if toAirPlay() {
                return false
            }
        }

        return true
    }

    /// Codecs Apple TV has no hardware decoder for, which the server's conversion re-encodes.
    private static let videoCodecsRequiringTranscode: Set<String> = [
        "mpeg2", "mpeg2video", "mp2v", "vc1", "wmv3", "vp9", "av1", "mpeg4", "mp4v",
        "msmpeg4v1", "msmpeg4v2", "msmpeg4v3",
    ]

    private static func requiresVideoTranscode(_ metadata: TitleMetadata) -> Bool {
        guard let codec = metadata.Media?.first?.videoCodec
                ?? metadata.Media?.first?.Part?.first?.Stream?.first(where: { $0.isVideo })?.codec else { return false }
        let normalized = codec.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
        return videoCodecsRequiringTranscode.contains(normalized)
    }
}

/// What the engine does to a given audio codec on the aether route.
///
/// Exists so the INFO sheet can tell the truth. Some codecs reach the decoder
/// as the file stored them, others are re-encoded to FLAC on-device before
/// they are packaged into the HLS segments AVPlayer consumes. Both are
/// on-device work with no server session behind them, which is why the sheet
/// used to describe them identically, but they are not the same thing and the
/// difference is exactly what a report of a hang needs to show.
enum AetherAudioDelivery {

    /// Codecs the engine passes through untouched, per `AetherPlayer.load`'s
    /// `audioBridgeMode: .lossless` note. Everything not listed here (TrueHD,
    /// DTS, DTS-HD MA, MP3, Opus and friends) is re-encoded to FLAC.
    ///
    /// Stored lowercased. `dca` is FFmpeg's name for the DTS family and is
    /// absent for the same reason DTS is: it gets the FLAC encode.
    static let streamCopiedCodecs: Set<String> = [
        "aac", "ac3", "eac3", "ec3",
    ]

    /// Whether the engine re-encodes this codec instead of copying it.
    static func isReencoded(codec: String?) -> Bool {
        guard let codec else { return false }
        let normalized = codec.lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        guard !normalized.isEmpty else { return false }
        return !streamCopiedCodecs.contains(normalized)
    }
}
