// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTrackRow.swift
//  Remedia
//
//  What a row of the player's audio or subtitle list says of its track, in three parts:
//  the language, which the row sets in its strongest type; under it, what tells the track from
//  another of its language (a commentary, descriptive audio, forced, SDH, what the track's own name
//  adds); and its format, which the row sets beside the language or under it, a badge for each of
//  its words: an audio track's familiar name and its channels ("Dolby Digital", "5.1"), a subtitle's
//  as one ("SRT"). A part with nothing to say is left out, and the second part never says the
//  language again.
//
//  The words are the ones the one-line subtitle had (`MediaTrack.audioMenuSubtitle`,
//  `subtitleMenuSubtitle`, which the system's own language options still read). Three things differ.
//  A Jellyfin server labels a stream that has no name itself ("English - Dolby Digital+ - 5.1 -
//  Default") and sends the label as the track's title: read as a name, it put "+ Default" under one
//  audio track and "English - SUBRIP" under every subtitle. A subtitle's name was shown whole
//  where it said more than its language ("English [Full]" under "English"): here it is its rest.
//  And rows of one list that would read alike say more, so that they do not.
//

import Foundation

nonisolated struct RemediaTrackRow: Equatable {
    /// The row's first line: the track's language.
    let language: String
    /// The second line: what tells the track from another of its language. Nil with nothing to say.
    let detail: String?
    /// The track's format, a badge for each word here ("Dolby Digital", "5.1"). Empty when the track
    /// names none.
    let format: [String]

    /// `says` are the second line's pieces, in order. A piece that is empty, or is the language over
    /// again, is left out. So is one that another piece says: in the app's other languages a role is
    /// another word ("Kommentar"), which a name in that language says itself ("Kommentar von …").
    init(language: String, says: [String?], format: [String]) {
        self.language = language
        let pieces = says.compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.caseInsensitiveCompare(language) != .orderedSame }
        let said = pieces.indices.filter { at in
            !pieces.indices.contains {
                $0 != at && pieces[$0].range(of: pieces[at], options: .caseInsensitive) != nil
                    && (pieces[$0].count != pieces[at].count || $0 < at)   // of two alike, the first stands
            }
        }.map { pieces[$0] }
        detail = said.isEmpty ? nil : said.joined(separator: " • ")
        self.format = format.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: - Audio

    /// An audio list's rows, in the order of its `tracks`.
    static func audio(_ tracks: [MediaTrack]) -> [RemediaTrackRow] {
        let names = tracks.map { rest(of: $0) }
        return toldApart(tracks) { at, inFull in
            let track = tracks[at]
            let named = inFull ? rest(of: track, inFull: true) : name(at, of: names, among: tracks)
            // "Commentary by Sam Mendes" already says what the role would.
            let role = named?.lowercased().contains("commentary") == true ? nil : track.audioRole
            return RemediaTrackRow(language: track.audioMenuTitle, says: [role, named], format: format(ofAudio: track))
        }
    }

    /// The name a format is known by, where the app's own labels give its codec's ("AC3", "E-AC3").
    /// Those labels are the Details pane's and the version badge's too, and stay as they are. The one
    /// label says "PCM" and the other "LPCM": a row says "PCM", as it always did.
    /// Where the app's label spells E-AC3 out ("Dolby Digital Plus"), the badge keeps the short form a
    /// Jellyfin server writes, which is the one its width was measured with.
    private static let familiar = ["AC3": "Dolby Digital", "E-AC3": "Dolby Digital+", "EAC3": "Dolby Digital+",
                                   "Dolby Digital Plus": "Dolby Digital+", "TrueHD": "Dolby TrueHD", "LPCM": "PCM"]

    /// An audio track's format in words, a badge each: its familiar name, then its channels ("Dolby
    /// Digital", "5.1"). A track that carries Atmos or DTS:X says that, whatever carries it: what
    /// carries it is in the Details pane. Names only: a format's logo is its maker's trademark, and
    /// the app draws none. Empty for a track that names no codec.
    // ponytail: two tracks of one language that carry Atmos over two codecs with as many channels read
    // alike, but for "Default": what carries each on its second line, in the pass for rows that read
    // alike, if such a file turns out to matter.
    static func format(ofAudio track: MediaTrack) -> [String] {
        guard let codec = track.codec else { return [] }
        // The app's own label: the codec's name, then the channels, then Atmos ("E-AC3 5.1 Atmos").
        var name = track.audioFormat
        let atmos = name.hasSuffix(" Atmos")
        if atmos { name.removeLast(" Atmos".count) }
        var channels = ""
        if let layout = name.range(of: #" \d+\.\d$"#, options: .regularExpression) {
            channels = String(name[layout].dropFirst())
            name.removeSubrange(layout)
        }
        // A spelling that label does not know it says in capitals, and the codec's own label knows
        // more of them ("a_ac3", "vorbis").
        if name == codec.uppercased() { name = track.formattedCodec }
        let carriesDTSX = track.profile?.range(of: "dts:x", options: .caseInsensitive) != nil
        return [atmos ? "Dolby Atmos" : carriesDTSX ? "DTS:X" : familiar[name] ?? name, channels]
    }

    /// What a track's own name adds, where that tells its row from another of its language. A name
    /// every row of the language wears separates nothing (an uploader's tag), a track of no
    /// language has only its name, and a commentary's speakers always stand.
    private static func name(_ at: Int, of names: [String?], among tracks: [MediaTrack]) -> String? {
        guard let own = names[at] else { return nil }
        let language = tracks[at].language
        if language == nil || own.lowercased().contains("commentary") { return own }
        return tracks.indices.contains { $0 != at && tracks[$0].language == language && names[$0] != own } ? own : nil
    }

    // MARK: - Subtitles

    /// A subtitle list's rows, in the order of its `tracks`.
    static func subtitles(_ tracks: [MediaTrack]) -> [RemediaTrackRow] {
        toldApart(tracks) { subtitle(tracks[$0], inFull: $1) }
    }

    private static func subtitle(_ track: MediaTrack, inFull: Bool) -> RemediaTrackRow {
        let language = track.subtitleMenuTitle
        // A track with no codec is none of the file's: the generated subtitles' row, whose title is the
        // app's own line (the model's download), shown as it is.
        guard track.codec != nil else { return RemediaTrackRow(language: language, says: [track.title], format: []) }

        var says: [String?] = []
        var said: [String?] = [track.codec, track.formattedCodec]
        if track.isForced {
            says.append(String(localized: "Forced"))
            said += ["Forced", String(localized: "Forced")]
        }
        if track.isHearingImpaired {
            says.append("SDH")
            said.append("SDH")
        }
        // The name without what the row says already: files are named in English, whatever the app speaks.
        let left = rest(of: track, without: said, inFull: inFull)
        // A name that is "Commentary" and no more is the role; one that names its speakers says it itself.
        let commentary = track.isCommentary || ownName(of: track)?.lowercased().contains("commentary") == true
        if commentary, left?.lowercased().contains("commentary") != true { says.append(String(localized: "Commentary")) }
        // With no language the first line is the track's name, whole: the second takes nothing from it.
        return RemediaTrackRow(language: language, says: says + [track.language == nil ? nil : left],
                               format: [track.formattedCodec])
    }

    // MARK: - Rows that would read alike

    /// A list's rows, each made by `row`. Rows that would read alike say more, where that tells some
    /// of them apart: first what is left of their names `inFull`, then which is the file's default.
    private static func toldApart(_ tracks: [MediaTrack],
                                  _ row: (_ at: Int, _ inFull: Bool) -> RemediaTrackRow) -> [RemediaTrackRow] {
        let named = retried(tracks.indices.map { row($0, false) }) { row($0, true) }
        return retried(named) { at in
            guard tracks[at].isDefault else { return named[at] }
            return RemediaTrackRow(language: named[at].language, says: [named[at].detail, String(localized: "Default")],
                                   format: named[at].format)
        }
    }

    /// `rows`, with each that reads as another does made `again`, where that tells some of them apart.
    private static func retried(_ rows: [RemediaTrackRow], _ again: (Int) -> RemediaTrackRow) -> [RemediaTrackRow] {
        let twins = rows.map { row in rows.indices.filter { rows[$0] == row } }
        let tried = rows.indices.map { twins[$0].count > 1 ? again($0) : rows[$0] }
        return rows.indices.map { at in twins[at].contains { tried[$0] != tried[at] } ? tried[at] : rows[at] }
    }

    // MARK: - A track's own name

    /// The name the file gives the track. A Jellyfin server labels a stream that has none itself,
    /// joining what it knows of it with " - ", and sends that label as both of the track's titles: no
    /// name of the file's. Both titles are alike too where a name says all the server would add
    /// ("English AAC Stereo Isolated Score"), so one with no " - " in it is the file's own. Nor is one
    /// that says "commentary" ever taken for a label: its speakers would go with it. And a subtitle
    /// file beside the film is labelled by the app, from the file's own name: a name too.
    private static func ownName(of track: MediaTrack) -> String? {
        guard let title = track.title else { return nil }
        let besideTheFilm = track.subtitleKey != nil || track.isExternal
        let label = title == track.extendedDisplayTitle && title.contains(" - ") && !title.lowercased().contains("commentary")
        return !besideTheFilm && label ? nil : title
    }

    /// What is left of the track's own name once its language, its format and `words` are out of it;
    /// nil when nothing is left to say. `inFull` is for a row that would read as another does: the
    /// name cut of its language and of `words` and of nothing else, so of no country and no format.
    // ponytail: the audio title's cleaner. So an audio format word in a subtitle's name ("Descriptive",
    // "Main") goes too: a cleaner of the subtitles' own if such a name turns out to matter. And a named
    // track costs about half a millisecond on a Mac, twice that for a name in its language's own tongue,
    // on the main thread as its list's menu opens: keep the answers by name if a film with dozens of
    // named subtitles is slow to open its menu.
    private static func rest(of track: MediaTrack, without words: [String?] = [], inFull: Bool = false) -> String? {
        guard let own = ownName(of: track) else { return nil }
        func cut(_ words: [String?]) -> String {
            let alternatives = Set(words.compactMap { $0 }.filter { !$0.isEmpty })
                .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
            guard !alternatives.isEmpty else { return own }
            return own.replacingOccurrences(of: "(?i)(?<![\\p{L}\\p{N}])(?:\(alternatives))(?![\\p{L}\\p{N}])",
                                            with: " ", options: .regularExpression)
        }
        // The words a name says its language in that stand by themselves: the first line's own, the
        // language's code, and its English name (files are named in English, whatever the app speaks).
        let code = track.languageCode
        func alone() -> [String?] {
            [track.language, code, code.flatMap { Locale.LanguageCode($0).identifier(.alpha3) },
             code.flatMap { Locale(identifier: "en").localizedString(forLanguageCode: $0) }]
        }
        if inFull {
            // A link, or a release's file name, is still no name of the track's: the cleaner's own two tests.
            guard !own.contains("://"),
                  !own.split(whereSeparator: \.isWhitespace).contains(where: { $0.split(separator: ".").count >= 4 })
            else { return nil }
            let whole = cut(words + alone())
                .replacingOccurrences(of: #"\(\W*\)|\[\W*\]"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/|~@:,;.-–—").union(.whitespaces))
                .replacingOccurrences(of: #"^[(\[]([^()\[\]]*)[)\]]$"#, with: "$1", options: .regularExpression)
            return whole.contains(where: \.isLetter) ? whole : nil
        }
        let name = cut(words)
        // Cut of its language in every tongue, a name that is only a way of saying it adds nothing.
        guard let short = AudioTrackTitle.description(of: name, language: track.language, languageCode: code)
        else { return nil }
        // That cut is what shows where it found nothing to cut (most names say no language), and where
        // the name says its language in one of the words that stand by themselves.
        if short == name.trimmingCharacters(in: .whitespacesAndNewlines) || cut(words + alone()) != name { return short }
        // But a name in its language's own tongue it leaves a stump ("Język polski": "Język"). Of such a
        // name only the format is cut, so it stands whole.
        return AudioTrackTitle.description(of: name, language: nil, languageCode: nil) ?? short
    }
}
