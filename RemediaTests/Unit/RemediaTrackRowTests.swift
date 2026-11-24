// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTrackRowTests.swift
//  RemediaTests
//
//  A row of the player's audio or subtitle list says its track in three parts. The
//  language is the row's first line. Under it stands what tells the track from another of its
//  language: a commentary, descriptive audio, forced, SDH, what the track's own name adds. And the
//  format stands at the row's trailing edge, on the language's line, a badge for each of its words:
//  an audio track's by its familiar name and its channels ("Dolby Digital+", "5.1"), a subtitle's as
//  one ("SRT"). Badges that have no room beside their language stand under it, on a line of their
//  own, so that neither is cut. A part with nothing to say is left out, and the second line never
//  says the language again. Rows of one list that would read alike say more: their names' rest in
//  full, and which is the file's default.
//

import XCTest
import UIKit
@testable import Remedia

@MainActor
final class RemediaTrackRowTests: XCTestCase {

    // MARK: - Tracks

    /// A stream with no name of its own, as a Jellyfin server sends it: the server's label
    /// ("English - Dolby Digital+ - 5.1 - Default") as the track's name and as both of its titles.
    private func labelled(_ id: Int, _ label: String, codec: String, channels: Int? = nil, isDefault: Bool = false) -> MediaTrack {
        MediaTrack(id: id, name: label, language: "English", languageCode: "eng", codec: codec, isDefault: isDefault,
                   extendedDisplayTitle: label, title: label, channels: channels)
    }

    /// The film's own sound: English, with no name.
    private var main: MediaTrack {
        labelled(1, "English - Dolby Digital+ - 5.1 - Default", codec: "eac3", channels: 6, isDefault: true)
    }

    /// A second English track, which the file names.
    private var commentary: MediaTrack {
        MediaTrack(id: 2, name: "Director's Commentary", language: "English", languageCode: "eng", codec: "ac3",
                   extendedDisplayTitle: "Director's Commentary - English - Dolby Digital - Stereo",
                   title: "Director's Commentary", channels: 2)
    }

    /// The row of `track` in the audio list of `tracks`.
    private func audio(_ track: MediaTrack, among tracks: [MediaTrack]) -> RemediaTrackRow {
        RemediaTrackRow.audio(tracks)[tracks.firstIndex { $0.id == track.id } ?? 0]
    }

    /// An audio track named `title`, listed beside a track of its language that has no name, and
    /// another format: the two rows never read alike.
    private func audio(named title: String, language: String = "English", code: String = "eng") -> RemediaTrackRow {
        let track = MediaTrack(id: 1, name: title, language: language, languageCode: code, codec: "ac3", title: title, channels: 2)
        let other = MediaTrack(id: 2, name: language, language: language, languageCode: code, codec: "aac", channels: 2)
        return audio(track, among: [track, other])
    }

    private func subtitleTrack(_ id: Int = 1, named title: String? = nil, forced: Bool = false, sdh: Bool = false,
                               codec: String = "subrip", language: String? = "English", code: String? = "eng",
                               label: String? = nil, file: String? = nil, isDefault: Bool = false) -> MediaTrack {
        MediaTrack(id: id, name: title ?? language ?? "", language: language, languageCode: code, codec: codec,
                   isDefault: isDefault, isForced: forced, isHearingImpaired: sdh, extendedDisplayTitle: label,
                   title: title, subtitleKey: file)
    }

    /// The row of a subtitle that is listed alone.
    private func subtitle(named title: String? = nil, forced: Bool = false, sdh: Bool = false, codec: String = "subrip",
                          language: String? = "English", code: String? = "eng", label: String? = nil,
                          file: String? = nil) -> RemediaTrackRow {
        RemediaTrackRow.subtitles([subtitleTrack(named: title, forced: forced, sdh: sdh, codec: codec, language: language,
                                                 code: code, label: label, file: file)])[0]
    }

    /// `format` is the row's badges with a bar between them ("Dolby Digital | 5.1"), nil for none.
    private func assertRow(_ row: RemediaTrackRow, _ language: String, _ detail: String?, _ format: String?,
                           _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        let badges = row.format.isEmpty ? nil : row.format.joined(separator: " | ")
        XCTAssertEqual([row.language, row.detail, badges], [language, detail, format], message, file: file, line: line)
    }

    // MARK: - Audio: the three parts

    func test_twoAudioTracksOfOneLanguage_areToldApartOnTheSecondLine_andTheirFormatsStandApart() {
        let tracks = [main, commentary]
        assertRow(audio(main, among: tracks), "English", nil, "Dolby Digital+ | 5.1",
                  "the film's own sound has nothing to say under its language: the server's label is no name")
        assertRow(audio(commentary, among: tracks), "English", "Director's Commentary", "Dolby Digital | 2.0")
        // A track that names no format has none: the row then ends in nothing.
        let bare = MediaTrack(id: 1, name: "English", language: "English", languageCode: "en")
        assertRow(audio(bare, among: [bare, commentary]), "English", nil, nil)
    }

    func test_descriptiveAudio_andACommentary_sayTheirRoleOnTheSecondLine() {
        let described = MediaTrack(id: 3, name: "Descriptive Audio", language: "English", languageCode: "eng", codec: "ac3",
                                   title: "Descriptive Audio", channels: 2)
        assertRow(audio(described, among: [main, described]), "English", "Audio Description", "Dolby Digital | 2.0")

        // The engine's flags, for a file that marks its tracks and names none.
        let flagged = MediaTrack(id: 4, name: "English", language: "English", codec: "aac", isAudioDescription: true, channels: 2)
        assertRow(audio(flagged, among: [main, flagged]), "English", "Audio Description", "AAC | 2.0")
        let marked = MediaTrack(id: 5, name: "English", language: "English", codec: "aac", isCommentary: true, channels: 2)
        assertRow(audio(marked, among: [main, marked]), "English", "Commentary", "AAC | 2.0")

        // A commentary that names its speakers says so itself: no "Commentary" in front of it.
        assertRow(audio(named: "Commentary by Sam Mendes"), "English", "Commentary by Sam Mendes", "Dolby Digital | 2.0")
        assertRow(audio(named: "Commentary"), "English", "Commentary", "Dolby Digital | 2.0")
    }

    func test_anAudioTracksOwnName_keepsWhatItAdds_andNeitherItsLanguageNorItsFormat() {
        assertRow(audio(named: "English DTS-HD MA 5.1 (Original)"), "English", "Original", "Dolby Digital | 2.0")
        assertRow(audio(named: "Isolated Score"), "English", "Isolated Score", "Dolby Digital | 2.0")
        assertRow(audio(named: "HDrezka 18+", language: "Русский", code: "rus"), "Русский", "HDrezka 18+", "Dolby Digital | 2.0")
        // A name that says only the language and the format adds nothing: there is no second line.
        for name in ["English", "ENG AC3 5.1", "Surround 5.1", "Anglais / English",
                     "Dolby TrueHD with Atmos / 7.1 / 15 Objects / 48 kHz / 6 401 kbps / 24 bit"] {
            assertRow(audio(named: name), "English", nil, "Dolby Digital | 2.0", name)
        }
    }

    func test_anAudioTracksName_isLeftOut_whereItTellsNoRowApart() {
        func track(_ id: Int, _ language: String?, _ title: String?) -> MediaTrack {
            MediaTrack(id: id, name: title ?? "", language: language, codec: "ac3", title: title, channels: 2)
        }
        // Alone in its language: the language already says which row it is.
        let lone = track(1, "English", "YAWNTiC")
        assertRow(audio(lone, among: [lone, track(2, "Hindi", "YAWNTiC")]), "English", nil, "Dolby Digital | 2.0")
        // The same word on every row of a language separates nothing, also where the rows read alike.
        let first = track(1, "English", "BTM"), second = track(2, "English", "BTM")
        assertRow(audio(first, among: [first, second]), "English", nil, "Dolby Digital | 2.0")
        // Two names in one language tell two rows apart.
        let dub = track(1, "Русский", "HDrezka"), other = track(2, "Русский", "LE-production")
        assertRow(audio(dub, among: [dub, other]), "Русский", "HDrezka", "Dolby Digital | 2.0")
        // A track of no language has only its name.
        let untagged = track(1, nil, "English")
        assertRow(audio(untagged, among: [untagged]), "Unknown Language", "English", "Dolby Digital | 2.0")
    }

    func test_aNameThatSaysAllTheServerWouldAdd_isStillTheFilesOwn() {
        // Both of a track's titles are alike for a stream with no name, where the server's label stands for
        // it, and also for a name that says all the label would add to it. The server joins its own with
        // " - ": a name with none in it is the file's.
        func named(_ title: String, id: Int = 2) -> MediaTrack {
            MediaTrack(id: id, name: title, language: "English", languageCode: "eng", codec: "aac",
                       extendedDisplayTitle: title, title: title, channels: 2)
        }
        let film = labelled(1, "English - AAC - Stereo - Default", codec: "aac", channels: 2, isDefault: true)
        let score = named("English AAC Stereo Isolated Score")
        assertRow(audio(score, among: [film, score]), "English", "Isolated Score", "AAC | 2.0")
        assertRow(audio(film, among: [film, score]), "English", nil, "AAC | 2.0")
        let cast = named("English AAC Stereo Commentary by the Cast")
        assertRow(audio(cast, among: [film, cast]), "English", "Commentary by the Cast", "AAC | 2.0")
        // Such a name that says its language and its format and no more still adds nothing.
        let plain = named("English AAC Stereo", id: 3)
        assertRow(audio(plain, among: [score, plain]), "English", nil, "AAC | 2.0")
        // A subtitle's name, the same way.
        assertRow(subtitle(named: "English Signs (ASS)", codec: "ass", label: "English Signs (ASS)"), "English", "Signs", "ASS")

        // A commentary is never taken for a label, though it be written as one: its speakers stand.
        let dashed = named("English - AAC - Stereo - Commentary by the Cast")
        assertRow(audio(dashed, among: [film, dashed]), "English", "Commentary by the Cast", "AAC | 2.0")
        assertRow(subtitle(named: "English - SUBRIP - Commentary by the Cast", label: "English - SUBRIP - Commentary by the Cast"),
                  "English", "Commentary by the Cast", "SRT")
    }

    // MARK: - Subtitles: the three parts

    func test_subtitleVariants_sayForcedAndSDHOnTheSecondLine_andTheirFormatsStandApart() {
        assertRow(subtitle(), "English", nil, "SRT")
        assertRow(subtitle(forced: true), "English", "Forced", "SRT")
        assertRow(subtitle(sdh: true, codec: "PGSSUB"), "English", "SDH", "PGS")
        assertRow(subtitle(forced: true, sdh: true), "English", "Forced • SDH", "SRT")
    }

    func test_aServersOwnLabel_isNoNameOfASubtitle_andAFilesLabelIsOne() {
        // The label a Jellyfin server makes for a stream with no name, sent as both of its titles.
        assertRow(subtitle(named: "English - Default - SUBRIP", label: "English - Default - SUBRIP"), "English", nil, "SRT")
        // A subtitle file beside the film is labelled by the app, from the file's own name.
        assertRow(subtitle(named: "English (Signs)", label: "English (Signs)", file: "Videos/1/1/Subtitles/3/Stream.srt"),
                  "English", "Signs", "SRT")
        assertRow(subtitle(named: "English", label: "English", file: "Videos/1/1/Subtitles/4/Stream.srt"),
                  "English", nil, "SRT")
    }

    func test_aSubtitlesName_thatSaysOnlyWhatTheRowSays_addsNothing() {
        assertRow(subtitle(named: "Forced", forced: true), "English", "Forced", "SRT")
        assertRow(subtitle(named: "English Forced", forced: true), "English", "Forced", "SRT")
        assertRow(subtitle(named: "Forced / PGS", forced: true, codec: "PGSSUB"), "English", "Forced", "PGS")
        assertRow(subtitle(named: "SDH / PGS", sdh: true, codec: "PGSSUB"), "English", "SDH", "PGS")
        assertRow(subtitle(named: "English (SDH)", sdh: true), "English", "SDH", "SRT")
        assertRow(subtitle(named: "PGS", codec: "PGSSUB"), "English", nil, "PGS")
        assertRow(subtitle(named: "English"), "English", nil, "SRT")
        // The language in its own tongue is the language still.
        assertRow(subtitle(named: "français", language: "French", code: "fra"), "French", nil, "SRT")
    }

    func test_aSubtitlesName_keepsItsMeaningfulRest_withoutTheLanguage() {
        assertRow(subtitle(named: "Signs & Songs", forced: true), "English", "Forced • Signs & Songs", "SRT")
        assertRow(subtitle(named: "English [Full]"), "English", "Full", "SRT")
        // What a name says that no flag does is kept as the name has it.
        assertRow(subtitle(named: "English Text SDH"), "English", "Text SDH", "SRT")
        assertRow(subtitle(named: "Commentary"), "English", "Commentary", "SRT")
        assertRow(subtitle(named: "Director's Commentary"), "English", "Director's Commentary", "SRT")
    }

    func test_aNameInItsLanguagesOwnTongue_isShownWhole_andNeverAsAStump() {
        // Names of a real server's answer (`JellyfinLiveFixtures`). Cut of the language in every tongue,
        // they were left "Język", "limba" and "Νέα".
        assertRow(subtitle(named: "Język polski", language: "Polish", code: "pol"), "Polish", "Język polski", "SRT")
        assertRow(subtitle(named: "limba română", language: "Romanian", code: "ron"), "Romanian", "limba română", "SRT")
        assertRow(subtitle(named: "Νέα Ελληνικά", language: "Greek", code: "ell"), "Greek", "Νέα Ελληνικά", "SRT")
        assertRow(subtitle(named: "Español (Latinoamericano)", language: "Spanish", code: "spa"),
                  "Spanish", "Español (Latinoamericano)", "SRT")
        assertRow(audio(named: "Język polski", language: "Polish", code: "pol"), "Polish", "Język polski", "Dolby Digital | 2.0")
        // A name that is only a way of saying the language still adds nothing.
        assertRow(subtitle(named: "polski", language: "Polish", code: "pol"), "Polish", nil, "SRT")
        assertRow(subtitle(named: "Español", language: "Spanish", code: "spa"), "Spanish", nil, "SRT")
        // A name that says its language in a word that stands by itself is still cut of it: the first
        // line's own word, the language's English name (files are named in English, whatever the app
        // speaks), or its code, as an uploader writes it.
        assertRow(subtitle(named: "English [Full]", language: "Englisch"), "Englisch", "Full", "SRT")
        assertRow(subtitle(named: "Englisch [Voll]", language: "Englisch"), "Englisch", "Voll", "SRT")
        assertRow(subtitle(named: "ENG (Full)"), "English", "Full", "SRT")
        assertRow(audio(named: "RUS: HDrezka Studio", language: "Russian", code: "rus"), "Russian", "HDrezka Studio", "Dolby Digital | 2.0")
        // A stream the engine alone knows has its language's tag for a first line.
        assertRow(subtitle(named: "English [Full]", language: "eng"), "eng", "Full", "SRT")
    }

    func test_aSubtitleOfNoLanguage_isNamedOnce() {
        // With no language the row's first line is the track's name: the second does not say it again.
        assertRow(subtitle(named: "Cantonese Traditional", language: nil, code: nil,
                           label: "Cantonese Traditional - Undefined - SUBRIP"),
                  "Cantonese Traditional", nil, "SRT")
        // Nor any part of it: a name that holds a flag's word or the codec's is whole on the first line.
        assertRow(subtitle(named: "Signs (ASS)", codec: "ass", language: nil, code: nil), "Signs (ASS)", nil, "ASS")
        assertRow(subtitle(named: "Director's Commentary", language: nil, code: nil), "Director's Commentary", nil, "SRT")
        // What the track's flags say still stands under it.
        assertRow(subtitle(named: "Signs (ASS)", forced: true, sdh: true, codec: "ass", language: nil, code: nil),
                  "Signs (ASS)", "Forced • SDH", "ASS")
    }

    // MARK: - Rows that would read alike

    func test_rowsThatWouldReadAlike_showTheirNamesRestInFull() {
        // A country only repeats the language, so a row by itself does not say it.
        let american = subtitleTrack(1, named: "English (United States)"), british = subtitleTrack(2, named: "English (United Kingdom)")
        assertRow(RemediaTrackRow.subtitles([american])[0], "English", nil, "SRT")
        assertRow(RemediaTrackRow.subtitles([american, subtitleTrack(2, forced: true)])[0], "English", nil, "SRT")
        // Side by side the two would both read "English": each says the rest of its name, whole.
        let rows = RemediaTrackRow.subtitles([american, british, subtitleTrack(3, forced: true)])
        assertRow(rows[0], "English", "United States", "SRT")
        assertRow(rows[1], "English", "United Kingdom", "SRT")
        assertRow(rows[2], "English", "Forced", "SRT")
        // Its flags' words and its codec's stay out of it.
        let signs = subtitleTrack(1, named: "English (United States) [SDH] / PGS", sdh: true, codec: "PGSSUB")
        let songs = subtitleTrack(2, named: "English (United Kingdom) [SDH] / PGS", sdh: true, codec: "PGSSUB")
        assertRow(RemediaTrackRow.subtitles([signs, songs])[0], "English", "SDH • United States", "PGS")

        // An audio list's rows, the same way: a name that says only a format tells its row from a twin
        // that has none. Where every twin wears the same name it still separates nothing.
        func sound(_ id: Int, _ title: String?) -> MediaTrack {
            MediaTrack(id: id, name: title ?? "English", language: "English", languageCode: "eng", codec: "ac3",
                       title: title, channels: 6)
        }
        let named = sound(1, "Surround 5.1"), bare = sound(2, nil)
        assertRow(audio(named, among: [named, bare]), "English", "Surround 5.1", "Dolby Digital | 5.1")
        assertRow(audio(bare, among: [named, bare]), "English", nil, "Dolby Digital | 5.1")
        let twin = sound(2, "Surround 5.1")
        assertRow(audio(named, among: [named, twin]), "English", nil, "Dolby Digital | 5.1")
        // A link, or a release's file name, is still no name of a track's.
        for junk in ["A.Film.2020.1080p.BluRay.x264-GRP", "Ripped by https://example.com"] {
            let tagged = sound(1, junk)
            assertRow(audio(tagged, among: [tagged, bare]), "English", nil, "Dolby Digital | 5.1", junk)
        }
    }

    func test_rowsThatStillReadAlike_sayWhichIsTheFilesDefault() {
        // Several subtitles of a disc: one language, one format, no names. The file's default says so.
        let disc = [subtitleTrack(1, codec: "PGSSUB"), subtitleTrack(2, codec: "PGSSUB", isDefault: true),
                    subtitleTrack(3, codec: "PGSSUB")]
        let rows = RemediaTrackRow.subtitles(disc)
        assertRow(rows[0], "English", nil, "PGS")
        assertRow(rows[1], "English", "Default", "PGS")
        assertRow(rows[2], "English", nil, "PGS")
        // After what else the row says.
        let forced = RemediaTrackRow.subtitles([subtitleTrack(1, forced: true, isDefault: true), subtitleTrack(2, forced: true)])
        assertRow(forced[0], "English", "Forced • Default", "SRT")
        assertRow(forced[1], "English", "Forced", "SRT")

        // A default track whose row reads as no other does not say it, and nor do twins that are all the default.
        let apart = RemediaTrackRow.subtitles([subtitleTrack(1, isDefault: true), subtitleTrack(2, forced: true)])
        assertRow(apart[0], "English", nil, "SRT")
        let both = RemediaTrackRow.subtitles([subtitleTrack(1, isDefault: true), subtitleTrack(2, isDefault: true)])
        assertRow(both[0], "English", nil, "SRT")

        // An audio list's rows, the same way: the film's own sound beside a second track of its format.
        let second = labelled(2, "English - Dolby Digital+ - 5.1", codec: "eac3", channels: 6)
        assertRow(audio(main, among: [main, second]), "English", "Default", "Dolby Digital+ | 5.1")
        assertRow(audio(second, among: [main, second]), "English", nil, "Dolby Digital+ | 5.1")
        // Names that tell the twins apart come first, and then nothing more is needed.
        let american = subtitleTrack(1, named: "English (United States)", isDefault: true)
        let named = RemediaTrackRow.subtitles([american, subtitleTrack(2, named: "English (United Kingdom)")])
        assertRow(named[0], "English", "United States", "SRT")
    }

    func test_aPieceOfTheSecondLine_thatAnotherPieceSays_isLeftOut() {
        // In the app's other languages a commentary's role is another word ("Kommentar"), which a name
        // in that language says itself: the two would stand side by side.
        let german = RemediaTrackRow(language: "Deutsch", says: ["Kommentar", "Kommentar von Greta Lindqvist"],
                                     format: ["Dolby Digital", "2.0"])
        assertRow(german, "Deutsch", "Kommentar von Greta Lindqvist", "Dolby Digital | 2.0")
        let flagged = RemediaTrackRow(language: "Deutsch", says: ["Erzwungen", "kommentar", "Kommentar von Greta Lindqvist"], format: [])
        assertRow(flagged, "Deutsch", "Erzwungen • Kommentar von Greta Lindqvist", nil)
        // Of two alike, the first stands.
        assertRow(RemediaTrackRow(language: "English", says: ["Forced", "forced"], format: []), "English", "Forced", nil)
        // Pieces that say different things all stand, and the language is still never said again.
        assertRow(RemediaTrackRow(language: "English", says: ["Forced", "SDH", nil, "english", "Signs & Songs"], format: []),
                  "English", "Forced • SDH • Signs & Songs", nil)
        // A badge with nothing in it is no badge.
        XCTAssertEqual(RemediaTrackRow(language: "English", says: [], format: ["AAC", " ", ""]).format, ["AAC"])
    }

    func test_theGeneratedSubtitlesRow_keepsItsNameAndItsStatusAsTheyAre() {
        func generated(_ status: String) -> RemediaTrackRow {
            RemediaTrackRow.subtitles([MediaTrack(id: UniversalPlayerViewModel.generatedSubtitleId, name: "English",
                                                  language: "English", title: status)])[0]
        }
        assertRow(generated("Generated, downloads 230 MB"), "English", "Generated, downloads 230 MB", nil)
        // The status is the app's own line, in the app's language: no word of it is taken for a
        // language or a format and cut.
        assertRow(generated("Generated in English (Stereo mix)"), "English", "Generated in English (Stereo mix)", nil)
    }

    // MARK: - The format, a badge each

    /// The badges of an audio track that is listed alone.
    private func badges(_ codec: String?, _ channels: Int? = nil, profile: String? = nil) -> [String] {
        RemediaTrackRow.audio([MediaTrack(id: 1, name: "English", language: "English", languageCode: "eng", codec: codec,
                                          channels: channels, profile: profile)])[0].format
    }

    func test_anAudioFormat_isSaidByItsFamiliarName_andItsChannels_aBadgeEach() {
        // Dolby's three, by the names a disc's case has, however a file spells the codec.
        for codec in ["ac3", "AC3", "a_ac3"] { XCTAssertEqual(badges(codec, 6), ["Dolby Digital", "5.1"], codec) }
        for codec in ["eac3", "a_eac3"] { XCTAssertEqual(badges(codec, 6), ["Dolby Digital+", "5.1"], codec) }
        for codec in ["truehd", "a_truehd"] { XCTAssertEqual(badges(codec, 8), ["Dolby TrueHD", "7.1"], codec) }
        // Every other codec the app's labels know, by the name they give it.
        let own: [(codec: String, profile: String?, name: String)] = [
            ("dts", nil, "DTS"), ("dca", nil, "DTS"), ("dca", "DTS-HD MA", "DTS-HD MA"), ("dts", "DTS-HD MA", "DTS-HD MA"),
            ("dtshd", nil, "DTS-HD"), ("dts-hd", nil, "DTS-HD"), ("dts-hd ma", nil, "DTS-HD MA"), ("dtshd-ma", nil, "DTS-HD MA"),
            ("aac", nil, "AAC"), ("flac", nil, "FLAC"), ("alac", nil, "ALAC"), ("opus", nil, "Opus"), ("vorbis", nil, "Vorbis"),
            ("mp3", nil, "MP3"), ("mp2", nil, "MP3"), ("pcm", nil, "PCM"), ("lpcm", nil, "PCM"), ("pcm_s24le", nil, "PCM"),
        ]
        for track in own {
            XCTAssertEqual(badges(track.codec, 2, profile: track.profile), [track.name, "2.0"], "\(track.codec) \(track.profile ?? "")")
        }
        // A codec no label knows is said as the row said it before: in capitals.
        XCTAssertEqual(badges("wmav2", 2), ["WMAV2", "2.0"])
        // The channels, as the app's label counts them. A track that names none has its format's badge alone.
        XCTAssertEqual([1, 2, 3, 6, 7, 8].map { badges("aac", $0).last }, ["1.0", "2.0", "3.0", "5.1", "6.1", "7.1"])
        XCTAssertEqual(badges("aac"), ["AAC"])
        XCTAssertEqual(badges("mp3"), ["MP3"], "a codec's own digits are no channels")
    }

    func test_aTrackThatCarriesAtmosOrDTSX_saysThat_whateverCarriesIt() {
        // The server's profile of the stream, with the word the app's mapper adds to it for Atmos.
        XCTAssertEqual(badges("truehd", 8, profile: "Dolby TrueHD + Dolby Atmos Atmos"), ["Dolby Atmos", "7.1"])
        XCTAssertEqual(badges("eac3", 6, profile: "Dolby Digital Plus + Dolby Atmos Atmos"), ["Dolby Atmos", "5.1"])
        XCTAssertEqual(badges("eac3", 6, profile: "Atmos"), ["Dolby Atmos", "5.1"])
        XCTAssertEqual(badges("dca", 8, profile: "DTS-HD MA + DTS:X"), ["DTS:X", "7.1"])
        XCTAssertEqual(badges("dts", 8, profile: "DTS-HD MA + DTS:X IMAX"), ["DTS:X", "7.1"])
        XCTAssertEqual(badges("dca", 8, profile: "DTS:X"), ["DTS:X", "7.1"])
        // A track that carries neither says its own format.
        XCTAssertEqual(badges("truehd", 8, profile: "Dolby TrueHD"), ["Dolby TrueHD", "7.1"])
        XCTAssertEqual(badges("dca", 6, profile: "DTS-HD MA"), ["DTS-HD MA", "5.1"])

        // Two tracks of one language that carry Atmos on as many channels then read alike, though one
        // is TrueHD and one E-AC3: the file's default says so, as any rows that read alike.
        func atmos(_ id: Int, _ codec: String, isDefault: Bool = false) -> MediaTrack {
            MediaTrack(id: id, name: "English", language: "English", languageCode: "eng", codec: codec, isDefault: isDefault,
                       channels: 8, profile: "Atmos")
        }
        let rows = RemediaTrackRow.audio([atmos(1, "truehd", isDefault: true), atmos(2, "eac3")])
        assertRow(rows[0], "English", "Default", "Dolby Atmos | 7.1")
        assertRow(rows[1], "English", nil, "Dolby Atmos | 7.1")
    }

    func test_aSubtitlesFormat_isOneBadge_andATrackThatNamesNoFormat_hasNone() {
        // Every subtitle codec the app's label knows, and one it does not.
        let known = [("subrip", "SRT"), ("srt", "SRT"), ("ass", "ASS"), ("ssa", "ASS"), ("pgs", "PGS"), ("hdmv_pgs_subtitle", "PGS"),
                     ("pgssub", "PGS"), ("dvdsub", "VOBSUB"), ("dvd_subtitle", "VOBSUB"), ("vobsub", "VOBSUB"), ("mov_text", "TX3G"),
                     ("webvtt", "WebVTT"), ("vtt", "WebVTT"), ("cc_dec", "CC"), ("dvb_teletext", "DVB_TELETEXT")]
        for (codec, badge) in known { XCTAssertEqual(subtitle(codec: codec).format, [badge], codec) }
        // No format, no badge: an audio track that names no codec, and the generated subtitles' row.
        XCTAssertEqual(badges(nil, 6), [])
        let generated = MediaTrack(id: UniversalPlayerViewModel.generatedSubtitleId, name: "English", language: "English",
                                   title: "Generated")
        XCTAssertEqual(RemediaTrackRow.subtitles([generated])[0].format, [])
    }

    // MARK: - The row on screen

    /// The list as the film player's menu holds it: 450 pt wide and as tall as its rows.
    private func hosted(_ list: CardTrackListView) -> UIView {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: CardTrackListView.menuWidth, height: 2000))
        list.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(list)
        NSLayoutConstraint.activate([
            list.topAnchor.constraint(equalTo: host.topAnchor),
            list.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            list.widthAnchor.constraint(equalToConstant: CardTrackListView.menuWidth),
            list.heightAnchor.constraint(lessThanOrEqualToConstant: PlayerRailPanelView.fullContentHeight),
        ])
        host.layoutIfNeeded()
        return host
    }

    /// The list's rows, from the top one down, by where each stands.
    private func rows(of list: CardTrackListView) -> [CardTrackRowButton] {
        func all(in view: UIView) -> [CardTrackRowButton] {
            (view as? CardTrackRowButton).map { [$0] } ?? view.subviews.flatMap(all)
        }
        return all(in: list).sorted { $0.convert($0.bounds, to: list).minY < $1.convert($1.bounds, to: list).minY }
    }

    private func row(of trackId: Int, in list: CardTrackListView, file: StaticString = #filePath,
                     line: UInt = #line) throws -> CardTrackRowButton {
        try XCTUnwrap(rows(of: list).first { $0.row.trackId == trackId }, "no row for track \(trackId)", file: file, line: line)
    }

    /// The labels a row shows.
    private func labels(in row: UIView) -> [UILabel] {
        func all(in view: UIView) -> [UILabel] {
            if view.isHidden { return [] }
            if let label = view as? UILabel { return (label.text ?? "").isEmpty ? [] : [label] }
            return view.subviews.flatMap(all)
        }
        return all(in: row)
    }

    private func words(in row: UIView) -> [String] { labels(in: row).compactMap { $0.text }.sorted() }

    /// Where the label that says `text` stands in its row.
    private func place(of text: String, in row: UIView, file: StaticString = #filePath, line: UInt = #line) throws -> CGRect {
        let label = try XCTUnwrap(labels(in: row).first { $0.text == text }, "the row does not say \(text)", file: file, line: line)
        return label.convert(label.bounds, to: row)
    }

    /// The marks a row shows: the tick of the track in use.
    private func marks(in row: UIView) -> [UIImageView] {
        func all(in view: UIView) -> [UIImageView] {
            if view.isHidden { return [] }
            return ((view as? UIImageView).map { [$0] } ?? []) + view.subviews.flatMap(all)
        }
        return all(in: row)
    }

    /// The row's format: the badges at its trailing edge. Nil for a row that shows none.
    private func formatLabel(in row: UIView) -> RemediaTrackFormatLabel? {
        func all(in view: UIView) -> [RemediaTrackFormatLabel] {
            if view.isHidden { return [] }
            return ((view as? RemediaTrackFormatLabel).map { [$0] } ?? []) + view.subviews.flatMap(all)
        }
        return all(in: row).first
    }

    /// The badges of a row's format, in the order they stand in.
    private func badges(in row: UIView, file: StaticString = #filePath, line: UInt = #line) throws -> [UILabel] {
        let format = try XCTUnwrap(formatLabel(in: row), "the row shows no format", file: file, line: line)
        return format.arrangedSubviews.compactMap { $0 as? UILabel }
    }

    /// The letters of the app's own badge, as the Info card draws it (`PlayerInfoBadgeView`).
    private let badgeFont = UIFont.systemFont(ofSize: 15, weight: .bold)

    /// How wide a badge of the app's look is around `word`: its letters, and 7 pt clear of each side.
    private func badgeWidth(_ word: String) -> CGFloat {
        ceil((word as NSString).size(withAttributes: [.font: badgeFont]).width) + 14
    }

    /// Where the badges of a row's format stand in it: a badge for each of `format` and no other, in
    /// one line, each in the app's badge look, and each whole.
    private func boxes(of format: [String], in row: UIView, file: StaticString = #filePath, line: UInt = #line) throws -> [CGRect] {
        let shown = try badges(in: row, file: file, line: line)
        XCTAssertEqual(shown.map { $0.text ?? "" }, format, "a badge for each word of the format, in order", file: file, line: line)
        let boxes = shown.map { $0.convert($0.bounds, to: row) }
        for (badge, box) in zip(shown, boxes) {
            let word = badge.text ?? ""
            // The app's badge: letters of 15 pt bold in a box 22 pt high, 7 pt clear of its sides, with an
            // outline of 2 pt and corners of 5. A badge squeezed narrower would cut its word.
            XCTAssertEqual(box.width, badgeWidth(word), accuracy: 0.5, "\(word) is whole in its badge", file: file, line: line)
            XCTAssertEqual(box.height, 22, accuracy: 0.5, file: file, line: line)
            XCTAssertEqual(badge.font, badgeFont, file: file, line: line)
            XCTAssertEqual(badge.layer.borderWidth, 2, "\(word) is outlined", file: file, line: line)
            XCTAssertEqual(badge.layer.cornerRadius, 5, file: file, line: line)
        }
        for (before, after) in zip(boxes, boxes.dropFirst()) {
            XCTAssertEqual(after.minX - before.maxX, 8, accuracy: 0.5, "two badges stand 8 pt apart", file: file, line: line)
            XCTAssertEqual(after.midY, before.midY, accuracy: 0.5, "and in one line", file: file, line: line)
        }
        return boxes
    }

    /// The format stands at the row's trailing edge, on the language's line, clear of the language.
    private func assertFormat(_ format: [String], standsBeside language: String, in row: UIView,
                              file: StaticString = #filePath, line: UInt = #line) throws {
        let title = try place(of: language, in: row, file: file, line: line)
        let boxes = try boxes(of: format, in: row, file: file, line: line)
        guard let first = boxes.first, let last = boxes.last else { return }
        XCTAssertEqual(last.maxX, row.bounds.width - 21, accuracy: 0.5,
                       "\(format) ends at the row's trailing edge, where a row's chevron does", file: file, line: line)
        XCTAssertGreaterThanOrEqual(first.minX, title.maxX + 15.5, "\(format) stands clear of \(language)", file: file, line: line)
        XCTAssertEqual(first.midY, title.midY, accuracy: 1, "\(format) stands on the line of \(language)", file: file, line: line)
    }

    /// The format stands under the language, where the language starts, and the language is whole.
    private func assertFormat(_ format: [String], standsUnder language: String, in row: UIView,
                              file: StaticString = #filePath, line: UInt = #line) throws {
        let title = try place(of: language, in: row, file: file, line: line)
        let whole = (language as NSString).size(withAttributes: [.font: CardTrackListView.Metrics.titleFont]).width
        XCTAssertGreaterThanOrEqual(title.width, whole - 0.5, "\(language) is whole", file: file, line: line)
        let boxes = try boxes(of: format, in: row, file: file, line: line)
        guard let first = boxes.first, let last = boxes.last else { return }
        XCTAssertEqual(first.minX, title.minX, accuracy: 0.5, "\(format) starts where \(language) does", file: file, line: line)
        XCTAssertGreaterThanOrEqual(first.minY, title.maxY - 1, "\(format) stands under \(language)", file: file, line: line)
        XCTAssertLessThanOrEqual(last.maxX, row.bounds.width - 21 + 0.5, "\(format) ends inside the row", file: file, line: line)
    }

    /// Each badge of the row wears `color`: its letters and its outline alike.
    private func assertBadges(in row: UIView, wear color: UIColor?, _ message: String,
                              file: StaticString = #filePath, line: UInt = #line) throws {
        let shown = try badges(in: row, file: file, line: line)
        XCTAssertFalse(shown.isEmpty, "the row shows no badge", file: file, line: line)
        for badge in shown {
            XCTAssertEqual(badge.textColor, color, "the letters of \(badge.text ?? ""): \(message)", file: file, line: line)
            XCTAssertEqual(badge.layer.borderColor, color?.cgColor, "the outline of \(badge.text ?? ""): \(message)",
                           file: file, line: line)
        }
    }

    func test_inTheAudioList_aFormatsBadgesStandAtTheTrailingEdgeOfItsLanguagesLine_orUnderALanguageTheyHaveNoRoomBeside() throws {
        // No language, and the widest badges a format has: "Unknown Language" cannot share its line with
        // them. And a second track of no language, which has something to tell it apart.
        let untagged = MediaTrack(id: 3, name: "", codec: "eac3", channels: 6)
        let untaggedTalk = MediaTrack(id: 4, name: "Director's Commentary", codec: "ac3", title: "Director's Commentary", channels: 2)
        let list = CardTrackListView.audioMenu(tracks: [main, commentary, untagged, untaggedTalk], selectedTrackId: 1,
                                               onSelect: { _ in })
        let host = hosted(list)
        defer { withExtendedLifetime(host) {} }   // the host holds the list's layout until the test is over

        // The film's own sound: one line, its language and its format's two badges.
        let first = try row(of: 1, in: list)
        XCTAssertEqual(words(in: first), ["5.1", "Dolby Digital+", "English"])
        XCTAssertEqual(first.bounds.height, 66, accuracy: 0.5, "a row with nothing to tell apart has no second line")
        try assertFormat(["Dolby Digital+", "5.1"], standsBeside: "English", in: first)
        // VoiceOver hears the format once, in words, and no badge by itself.
        let spoken = try XCTUnwrap(formatLabel(in: first))
        XCTAssertTrue(spoken.isAccessibilityElement)
        XCTAssertEqual(spoken.accessibilityLabel, "Dolby Digital+ 5.1")
        XCTAssertTrue(spoken.arrangedSubviews.allSatisfy { !$0.isAccessibilityElement })

        // The commentary: what tells it apart under its language, its badges where the other row's are.
        let second = try row(of: 2, in: list)
        XCTAssertEqual(words(in: second), ["2.0", "Director's Commentary", "Dolby Digital", "English"])
        XCTAssertEqual(second.bounds.height, 86, accuracy: 0.5)
        try assertFormat(["Dolby Digital", "2.0"], standsBeside: "English", in: second)
        let language = try place(of: "English", in: second)
        let detail = try place(of: "Director's Commentary", in: second)
        XCTAssertEqual(detail.minX, language.minX, accuracy: 0.5, "the second line starts where the language does")
        XCTAssertGreaterThanOrEqual(detail.minY, language.maxY - 1, "the second line stands under the language")
        // At rest the badges wear the second line's colour, which is not a label's own.
        let detailLabel = try XCTUnwrap(labels(in: second).first { $0.text == "Director's Commentary" })
        XCTAssertEqual(detailLabel.textColor, CardTrackListView.Metrics.secondaryColor, "premise: the second line's colour at rest")
        XCTAssertNotEqual(detailLabel.textColor, UILabel().textColor)
        try assertBadges(in: second, wear: detailLabel.textColor, "at rest, as dim as the second line")
        try assertBadges(in: first, wear: CardTrackListView.Metrics.secondaryColor, "also in a row that has no second line")

        // A language its badges have no room beside keeps its line to itself, whole. The badges stand under
        // it, where it starts, on the line a second line would have: the row is one line taller.
        XCTAssertFalse(RemediaTrackRowFormat.fits(["Dolby Digital+", "5.1"], beside: "Unknown Language"), "premise")
        let third = try row(of: 3, in: list)
        XCTAssertEqual(words(in: third), ["5.1", "Dolby Digital+", "Unknown Language"])
        XCTAssertEqual(third.bounds.height, 86, accuracy: 0.5, "one line taller than a row of one line")
        try assertFormat(["Dolby Digital+", "5.1"], standsUnder: "Unknown Language", in: third)
        XCTAssertEqual(try place(of: "Unknown Language", in: third).minY, language.minY, accuracy: 0.5,
                       "the language stands where a two-line row's does")
        let under = try XCTUnwrap(try boxes(of: ["Dolby Digital+", "5.1"], in: third).first)
        XCTAssertEqual(under.midY, detail.midY, accuracy: 1, "the badges stand on the line a second line does")
        try assertBadges(in: third, wear: CardTrackListView.Metrics.secondaryColor, "under the language as beside it")
        XCTAssertEqual(formatLabel(in: third)?.accessibilityLabel, "Dolby Digital+ 5.1")

        // With something to tell the track apart, that stands under the badges: the language, its
        // format, what tells it apart. The row is taller than a two-line row by the badges' line.
        let fourth = try row(of: 4, in: list)
        XCTAssertEqual(words(in: fourth), ["2.0", "Director's Commentary", "Dolby Digital", "Unknown Language"])
        XCTAssertEqual(fourth.bounds.height, 116, accuracy: 0.5, "taller than a two-line row by the badges' line")
        try assertFormat(["Dolby Digital", "2.0"], standsUnder: "Unknown Language", in: fourth)
        let name = try place(of: "Unknown Language", in: fourth)
        let told = try place(of: "Director's Commentary", in: fourth)
        let badge = try XCTUnwrap(try boxes(of: ["Dolby Digital", "2.0"], in: fourth).first)
        XCTAssertEqual(name.minY, language.minY, accuracy: 0.5)
        XCTAssertEqual(badge.midY, under.midY, accuracy: 0.5, "the badges stand where the other row's do")
        XCTAssertEqual(told.minX, name.minX, accuracy: 0.5, "the second line starts where the language does")
        XCTAssertGreaterThanOrEqual(told.minY, badge.maxY, "and stands under the badges")
        XCTAssertEqual(fourth.bounds.height - told.maxY, second.bounds.height - detail.maxY, accuracy: 0.5,
                       "as far from the row's foot as any second line")
    }

    func test_whetherBadgesHaveRoomBesideALanguage_isMeasured_inEveryLanguageOfTheApp() {
        typealias M = CardTrackListView.Metrics
        // What the app calls a track of no language, in its eight languages: none has room beside a
        // Dolby pair, and each has room beside a subtitle's one badge.
        for unknown in ["Unknown Language", "Unbekannte Sprache", "Άγνωστη γλώσσα", "Idioma desconocido", "Langue inconnue",
                        "Lingua sconosciuta", "Onbekende taal", "Idioma desconhecido"] {
            XCTAssertFalse(RemediaTrackRowFormat.fits(["Dolby Digital+", "5.1"], beside: unknown), unknown)
            XCTAssertFalse(RemediaTrackRowFormat.fits(["Dolby Atmos", "7.1"], beside: unknown), unknown)
            XCTAssertTrue(RemediaTrackRowFormat.fits(["SRT"], beside: unknown), unknown)
        }
        // A language's own name: most have the room, and German's longest have not, beside the same badges.
        for language in ["English", "Deutsch", "Spanisch", "Italienisch"] {
            XCTAssertTrue(RemediaTrackRowFormat.fits(["Dolby Digital+", "5.1"], beside: language), language)
        }
        for language in ["Niederländisch", "Vietnamesisch", "Norwegisch (Bokmål)"] {
            XCTAssertFalse(RemediaTrackRowFormat.fits(["Dolby Digital+", "5.1"], beside: language), language)
        }
        XCTAssertTrue(RemediaTrackRowFormat.fits(["DTS", "5.1"], beside: "Niederländisch"), "narrower badges leave it the room")

        // By measuring, and by nothing else: the language in its type, the gap, and the badges, against
        // the room a row of the menu has for its words. A language a letter longer each time crosses it once.
        let room = CardTrackListView.menuWidth - 2 * M.rowInset - M.titleX - M.checkColumnX
        XCTAssertEqual(room, 318, "premise: a row's words have 318 pt")
        for format in [["SRT"], ["Dolby Digital", "2.0"], ["Dolby Digital+", "5.1"]] {
            let badges = format.map(badgeWidth).reduce(0, +) + 8 * CGFloat(format.count - 1)
            let ladder = (1...30).map { String(repeating: "n", count: $0) }
            for language in ladder {
                let wide = ceil((language as NSString).size(withAttributes: [.font: M.titleFont]).width)
                XCTAssertEqual(RemediaTrackRowFormat.fits(format, beside: language), wide + 16 + badges <= room,
                               "\(format) beside a language \(wide) pt wide")
            }
            XCTAssertTrue(RemediaTrackRowFormat.fits(format, beside: ladder[0]))
            XCTAssertFalse(RemediaTrackRowFormat.fits(format, beside: ladder[29]), "premise: the ladder crosses the room")
        }
    }

    func test_theFormatsLabel_wearsTheColourItIsHanded_onItsLettersAndItsOutlines_andSaysItsWordsOnce() {
        let label = RemediaTrackFormatLabel()
        label.say(["Dolby Atmos", "7.1"])
        let shown = label.arrangedSubviews.compactMap { $0 as? UILabel }
        XCTAssertEqual(shown.map { $0.text ?? "" }, ["Dolby Atmos", "7.1"])
        // What a row in focus hands it: its second line's colour on the white of the row.
        for color in [UIColor.black.withAlphaComponent(0.6), CardTrackListView.Metrics.secondaryColor] {
            label.textColor = color
            XCTAssertEqual(shown.map { $0.textColor }, [color, color])
            XCTAssertEqual(shown.map { $0.layer.borderColor }, [color.cgColor, color.cgColor])
        }
        XCTAssertTrue(label.isAccessibilityElement)
        XCTAssertEqual(label.accessibilityLabel, "Dolby Atmos 7.1")
    }

    // MARK: - In focus

    /// A page that sends tvOS's own focus where a test wants it.
    private final class FocusHost: UIViewController {
        var wanted: UIView?
        override var preferredFocusEnvironments: [UIFocusEnvironment] { wanted.map { [$0] } ?? super.preferredFocusEnvironments }
    }

    func test_inFocus_theBadgesWearTheFocusedRowsSecondLineColour_andTheRowsOwnAgainOnceFocusLeaves() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let page = FocusHost()
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            appWindow?.makeKey()
        }
        let list = CardTrackListView.audioMenu(tracks: [main, commentary], selectedTrackId: 1, onSelect: { _ in })
        let host = hosted(list)
        host.frame.origin = CGPoint(x: 200, y: 100)
        page.view.addSubview(host)
        page.view.layoutIfNeeded()
        let film = try row(of: 1, in: list), talk = try row(of: 2, in: list)

        /// Moves tvOS's own focus onto `row`, and waits for the row to have taken its look.
        func focus(_ row: CardTrackRowButton) async throws {
            page.wanted = row
            for _ in 0..<150 where !row.isFocused {
                if !window.isKeyWindow { window.makeKey() }
                page.setNeedsFocusUpdate()
                page.updateFocusIfNeeded()
                try? await Task.sleep(for: .milliseconds(20))
            }
            page.wanted = nil
            try XCTSkipUnless(row.isFocused, "this simulator gave the test's window no focus")
            let title = try XCTUnwrap(labels(in: row).first { $0.text == "English" })
            for _ in 0..<100 where title.textColor != .black { try? await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(title.textColor, .black, "premise: a row in focus is dark on white")
        }
        let rest = CardTrackListView.Metrics.secondaryColor
        try assertBadges(in: film, wear: rest, "premise: at rest")
        try assertBadges(in: talk, wear: rest, "premise: at rest")

        // The commentary's row in focus: its second line is dark on the white of the row, and so are its badges.
        try await focus(talk)
        let detail = try XCTUnwrap(labels(in: talk).first { $0.text == "Director's Commentary" })
        XCTAssertEqual(detail.textColor, UIColor.black.withAlphaComponent(0.6), "premise: the second line's colour in focus")
        try assertBadges(in: talk, wear: detail.textColor, "in focus, the second line's colour")
        try assertBadges(in: film, wear: rest, "the row focus is not on keeps its own")

        // Focus on the other row: the first is at rest again, and the one-line row wears the colour in its turn.
        try await focus(film)
        try assertBadges(in: talk, wear: rest, "at rest again once focus has left")
        try assertBadges(in: film, wear: UIColor.black.withAlphaComponent(0.6), "in focus, in a row that has no second line")
    }

    func test_theMarkOfTheTrackInUse_isItsRowsOwn_soItShowsWhileFocusIsOnAnotherRow() throws {
        let list = CardTrackListView.audioMenu(tracks: [main, commentary], selectedTrackId: 2, onSelect: { _ in })
        let host = hosted(list)
        defer { withExtendedLifetime(host) {} }

        // No row is in focus here, as the row of the track in use is not while focus is on another row.
        let inUse = try row(of: 2, in: list)
        XCTAssertTrue(inUse.isChecked)
        let mark = try XCTUnwrap(marks(in: inUse).first, "the row of the track in use shows its mark out of focus")
        XCTAssertEqual(marks(in: inUse).count, 1)
        XCTAssertEqual(mark.tintColor, .white, "out of focus the mark is white on the menu's glass")
        XCTAssertGreaterThan(mark.bounds.width, 0)
        XCTAssertGreaterThan(mark.alpha, 0.99)

        let other = try row(of: 1, in: list)
        XCTAssertFalse(other.isChecked)
        XCTAssertTrue(marks(in: other).isEmpty)
    }

    func test_inTheSubtitleList_onAndOffKeepTheirNames_andTheLanguagesRowsSayTheirTracksInParts() throws {
        let generated = MediaTrack(id: UniversalPlayerViewModel.generatedSubtitleId, name: "English", language: "English",
                                   title: "Generated")
        // And a subtitle of no language, which its row names by its own name: a long first line.
        let unnamed = subtitleTrack(5, named: "Signs, Songs and Captions", language: nil, code: nil)
        let tracks = [subtitleTrack(1), subtitleTrack(2, forced: true), subtitleTrack(3, sdh: true, codec: "PGSSUB"), generated,
                      unnamed]
        let list = CardTrackListView.subtitleMenu(tracks: tracks, selectedTrackId: 2, onTrackId: 2, onSelect: { _ in })
        let host = hosted(list)
        defer { withExtendedLifetime(host) {} }

        // The menu's first rows are On and Off, as before: no track's, so they show no format.
        let top = rows(of: list)
        XCTAssertEqual(top.prefix(2).map { $0.row.title }, ["On", "Off"])
        XCTAssertEqual(top.prefix(2).map { $0.isChecked }, [true, false])
        XCTAssertTrue(top.allSatisfy { formatLabel(in: $0) == nil })

        // The tracks are one level in, under Language. The list makes its rows anew there, and a host
        // of its own lays them out from the top: out of a window, nothing else runs that pass again.
        let language = try XCTUnwrap(top.first { $0.showsChevron && $0.row.title == "Language" })
        language.onTap?()
        let inside = hosted(list)
        defer { withExtendedLifetime(inside) {} }

        // A subtitle's format is one badge, in the look an audio track's have.
        let plain = try row(of: 1, in: list)
        XCTAssertEqual(words(in: plain), ["English", "SRT"])
        XCTAssertEqual(plain.bounds.height, 66, accuracy: 0.5)
        try assertFormat(["SRT"], standsBeside: "English", in: plain)
        try assertBadges(in: plain, wear: CardTrackListView.Metrics.secondaryColor, "at rest")
        XCTAssertEqual(formatLabel(in: plain)?.accessibilityLabel, "SRT")

        let forced = try row(of: 2, in: list)
        XCTAssertEqual(words(in: forced), ["English", "Forced", "SRT"])
        XCTAssertTrue(forced.isChecked)
        try assertFormat(["SRT"], standsBeside: "English", in: forced)

        let sdh = try row(of: 3, in: list)
        XCTAssertEqual(words(in: sdh), ["English", "PGS", "SDH"])
        try assertFormat(["PGS"], standsBeside: "English", in: sdh)

        // A first line its one badge has no room beside is whole, with the badge under it.
        let long = try row(of: 5, in: list)
        XCTAssertEqual(words(in: long), ["SRT", "Signs, Songs and Captions"])
        XCTAssertEqual(long.bounds.height, 86, accuracy: 0.5, "one line taller than a row of one line")
        try assertFormat(["SRT"], standsUnder: "Signs, Songs and Captions", in: long)

        // The generated subtitles' row: its name, and its status under it, which the model's download
        // rewrites. It names no format, so it has no badge.
        let made = try row(of: UniversalPlayerViewModel.generatedSubtitleId, in: list)
        XCTAssertEqual(words(in: made), ["English", "Generated"])
        XCTAssertNil(formatLabel(in: made), "no format, no badge")
        list.updateTrack(UniversalPlayerViewModel.generatedSubtitleId, subtitle: "Downloading 42%")
        XCTAssertEqual(words(in: made), ["Downloading 42%", "English"])
        let name = try place(of: "English", in: made)
        let status = try place(of: "Downloading 42%", in: made)
        XCTAssertEqual(status.minX, name.minX, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(status.minY, name.maxY - 1)
    }

    func test_inBothLists_rowsThatWouldReadAlike_areToldApart() throws {
        // The film's own sound beside a second track of its language and its format, neither of them named.
        let second = labelled(2, "English - Dolby Digital+ - 5.1", codec: "eac3", channels: 6)
        let sound = CardTrackListView.audioMenu(tracks: [main, second], selectedTrackId: 1, onSelect: { _ in })
        let host = hosted(sound)
        defer { withExtendedLifetime(host) {} }
        let film = try row(of: 1, in: sound), other = try row(of: 2, in: sound)
        XCTAssertEqual(words(in: film), ["5.1", "Default", "Dolby Digital+", "English"])
        XCTAssertEqual(words(in: other), ["5.1", "Dolby Digital+", "English"])

        // Two subtitles a country apart, and two of a disc that have no names.
        let tracks = [subtitleTrack(1, named: "English (United States)"), subtitleTrack(2, named: "English (United Kingdom)"),
                      subtitleTrack(3, codec: "PGSSUB", isDefault: true), subtitleTrack(4, codec: "PGSSUB")]
        let list = CardTrackListView.subtitleMenu(tracks: tracks, selectedTrackId: 1, onTrackId: 1, onSelect: { _ in })
        let outside = hosted(list)
        defer { withExtendedLifetime(outside) {} }
        let language = try XCTUnwrap(rows(of: list).first { $0.showsChevron && $0.row.title == "Language" })
        language.onTap?()
        let inside = hosted(list)
        defer { withExtendedLifetime(inside) {} }
        let said = try (1...4).map { words(in: try row(of: $0, in: list)) }
        XCTAssertEqual(said, [["English", "SRT", "United States"], ["English", "SRT", "United Kingdom"],
                              ["Default", "English", "PGS"], ["English", "PGS"]])
    }
}
