// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// The Information, Languages and Accessibility columns at the foot of a film's or a show's page:
/// what each says of a title, from its details and the tracks of its first file.
nonisolated enum RemediaInfoColumns {
    struct Row: Equatable, Sendable {
        let label: String
        let value: String
    }

    struct Column: Equatable, Sendable {
        let title: String
        let rows: [Row]
    }

    /// Information, Languages and Accessibility, in that order. Languages and Accessibility always
    /// say something, so each column has a row.
    static func columns(of detail: MediaItemDetail) -> [Column] {
        var info: [Row] = []
        if let year = detail.item.year { info.append(Row(label: String(localized: "Released"), value: "\(year)")) }
        if let runtime = detail.item.runtime, runtime > 0 {
            info.append(Row(label: String(localized: "Run Time"), value: Self.runtime(runtime)))
        }
        if let rated = detail.contentRating, !rated.isEmpty { info.append(Row(label: String(localized: "Rated"), value: rated)) }
        if !detail.genres.isEmpty {
            info.append(Row(label: String(localized: "Genres"), value: detail.genres.prefix(4).joined(separator: ", ")))
        }
        if !detail.studios.isEmpty {
            info.append(Row(label: String(localized: "Studio"), value: detail.studios.prefix(2).joined(separator: ", ")))
        }

        // Languages: from the first file's tracks.
        let source = detail.primarySource
        var languages: [Row] = []
        if let audio = source?.audioTracks, !audio.isEmpty {
            let names = uniqueOrdered(audio.compactMap { languageName($0.language) })
            if !names.isEmpty { languages.append(Row(label: String(localized: "Audio"), value: names.joined(separator: ", "))) }
        }
        if let subtitles = source?.subtitleTracks, !subtitles.isEmpty {
            let names = uniqueOrdered(subtitles.compactMap { track -> String? in
                guard let name = languageName(track.language) else { return nil }
                return track.isHearingImpaired ? "\(name) (SDH)" : name
            })
            if !names.isEmpty { languages.append(Row(label: String(localized: "Subtitles"), value: names.joined(separator: ", "))) }
        }
        if languages.isEmpty { languages.append(Row(label: String(localized: "Audio"), value: String(localized: "Unknown"))) }

        // Accessibility: SDH and audio description, from the tracks.
        var access: [Row] = []
        let hasSDH = source?.subtitleTracks.contains { $0.isHearingImpaired } ?? false
        let hasAD = source?.audioTracks.contains {
            ($0.title ?? $0.extendedTitle ?? "").localizedCaseInsensitiveContains("descri")
        } ?? false
        if hasSDH {
            access.append(Row(label: "SDH", value: String(localized: "Subtitles for the deaf and hard of hearing are available.")))
        }
        if hasAD { access.append(Row(label: "AD", value: String(localized: "Audio descriptions are available."))) }
        if access.isEmpty { access.append(Row(label: "", value: String(localized: "No accessibility features detected."))) }

        return [Column(title: String(localized: "Information"), rows: info),
                Column(title: String(localized: "Languages"), rows: languages),
                Column(title: String(localized: "Accessibility"), rows: access)]
    }

    /// A language's name in the device's language, from its code; the code itself where it has none.
    static func languageName(_ code: String?) -> String? {
        guard let code, !code.isEmpty else { return nil }
        if let name = Locale.current.localizedString(forLanguageCode: code) { return name.capitalized }
        return code.uppercased()
    }

    private static func uniqueOrdered(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    private static func runtime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded()); let h = total / 3600, m = (total % 3600) / 60
        if h > 0 { return m > 0 ? String(localized: "\(h)h \(m)m") : String(localized: "\(h)h") }
        return String(localized: "\(m) min")
    }
}
