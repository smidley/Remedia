// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
@testable import Remedia

/// The Apple TV app's languages: English, German, French and Greek, which it had, and Spanish, Italian, Dutch
/// and Portuguese. The translations are in `Scripts/translations`, written into the String
/// Catalogs by `Scripts/translate.py`.
final class RemediaLanguagesTests: XCTestCase {
    /// Beside English, which is what the code is written in.
    private let languages = ["de", "el", "es", "fr", "it", "nl", "pt-BR"]
    /// The source tree this file is in.
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func strings(in language: String, file: StaticString = #filePath, line: UInt = #line) throws -> Bundle {
        let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"),
                                 "the built app has no \(language)", file: file, line: line)
        return try XCTUnwrap(Bundle(path: path), file: file, line: line)
    }

    /// Fails when a language is in the catalogs and not in the built app, or was taken out.
    func test_theAppleTVApp_carriesEightLanguages() {
        let carried = Set(Bundle.main.localizations)

        for language in languages + ["en"] {
            XCTAssertTrue(carried.contains(language), "\(language) is not in the built app, which has \(carried.sorted())")
        }
    }

    /// Remedia's own screens were English in every language: their strings were in no catalog.
    /// Fails when `translate.py` no longer adds them (`en.json`), or a language's file lost them.
    func test_stringsOfRemediasOwn_areTranslated_inEveryLanguage() throws {
        for language in languages {
            let bundle = try strings(in: language)
            for key in ["Add User", "All Titles", "More to Request"] {
                let shown = bundle.localizedString(forKey: key, value: "\u{0}", table: nil)
                XCTAssertNotEqual(shown, "\u{0}", "\(language) has no text for \(key)")
                XCTAssertNotEqual(shown, key, "\(language) shows the English for \(key)")
            }
        }
    }

    /// A string the app had in German, French and Greek is in the four new languages too.
    func test_aStringTheAppAlwaysHad_isTranslated_inTheNewLanguages() throws {
        for language in ["es", "it", "nl", "pt-BR"] {
            let shown = try strings(in: language).localizedString(forKey: "Continue Watching", value: "\u{0}", table: nil)
            XCTAssertFalse(["\u{0}", "Continue Watching"].contains(shown), "\(language) shows \(shown)")
        }
    }

    /// A count keeps its two forms, which a translation file writes as the catalog's own object.
    /// Fails when a plural was written as plain text, which shows "1 episodios".
    func test_aCount_hasItsOwnFormForOne_inANewLanguage() throws {
        for language in ["es", "it", "nl", "pt-BR"] {
            let format = try strings(in: language).localizedString(forKey: "%lld Episodes", value: nil, table: nil)
            let one = String.localizedStringWithFormat(format, 1), several = String.localizedStringWithFormat(format, 5)

            XCTAssertTrue(one.contains("1") && several.contains("5"), "\(language): \(one), \(several)")
            XCTAssertNotEqual(one.replacingOccurrences(of: "1", with: ""), several.replacingOccurrences(of: "5", with: ""),
                              "\(language) has one form for one and for five: \(one), \(several)")
        }
    }

    /// A genre's, a mood's and a holiday's name is shown as the list that defines it has it, so
    /// the list writes it as `String(localized:)`. A plain `name: "Christmas"` is shown in
    /// English in every language, and nothing else says so: the compiler lists only a string
    /// written that way, and the name is found in every language's file all the same. The lists
    /// are read from the source tree.
    ///
    /// Fails after a merge that added a holiday, a mood or a genre with a plain name, or that
    /// took another branch's side on these lines.
    func test_theNamesOfGenresMoodsAndHolidays_areWrittenToBeTranslated() throws {
        let plain = try NSRegularExpression(pattern: #"(RemediaHoliday\(|key: "[a-z-]+", )name: ""#)

        for (file, names) in [("RemediaGenres.swift", 14), ("RemediaMoods.swift", 6), ("RemediaSeasons.swift", 3)] {
            let source = try String(contentsOf: root.appendingPathComponent("RemediaCore/Remedia/\(file)"), encoding: .utf8)
            let whole = NSRange(source.startIndex..., in: source)

            XCTAssertEqual(plain.numberOfMatches(in: source, range: whole), 0, "\(file) has a name that is not translated")
            XCTAssertGreaterThanOrEqual(source.components(separatedBy: "name: String(localized: \"").count - 1, names,
                                        "\(file) no longer writes its names to be translated")
        }
    }

    /// Inherited texts that run over. Three Greek ones `SettingsDescriptorLengthTests` excuses too
    /// (`knownOverflow`, "waiting on their translator"). The German of Send Diagnostics, which that
    /// test never measured, since the English is reworded (the app's name): its row is hidden
    /// (`RemediaScope.backend`), so its text is left as it is.
    private let excusedLongTexts: Set<String> = ["el autoSkipAds", "el generatedSubtitles", "el instantResume", "de sendDiagnostics"]

    /// A settings description has three lines of the left panel, in every language, and a longer
    /// one is cut. `test_everyDescriptionFitsThePanel` measures that, but finds a
    /// language's text by the English a description shows, which is the catalog's key only while
    /// nothing reworded it: the descriptions reworded under their keys, and the rows only
    /// Remedia has (`SettingsDescriptorStore.remedia`), it measured in English alone.
    /// This one finds the key first, in the
    /// catalog in the source tree, by the English the key shows.
    ///
    /// Fails when a description is over three lines in a language: shorten that language's text
    /// (`python3 Scripts/translate.py --take <language> <a file of key -> text>`). Fails too when
    /// a description is shown by no key of the catalog, which is a description nothing translates.
    @MainActor
    func test_everySettingsDescription_fitsItsPanel_inEveryLanguage_alsoTheRewordedOnesAndRemediasOwn() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("Remedia/Localizable.xcstrings"))
        let read = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try XCTUnwrap(read["strings"] as? [String: [String: Any]])
        // The English each key shows -> the key.
        var keys: [String: String] = [:]
        for (key, entry) in entries {
            let english = ((entry["localizations"] as? [String: Any])?["en"] as? [String: Any])?["stringUnit"] as? [String: Any]
            keys[english?["value"] as? String ?? key] = key
        }
        let bundles = try languages.map { ($0, try strings(in: $0)) }
        let all = SettingsDescriptorStore.descriptors.merging(SettingsDescriptorStore.remedia) { _, ours in ours }
        var measured = 0

        for (id, descriptor) in all.sorted(by: { $0.key < $1.key }) {
            let english = descriptor.description
            XCTAssertLessThanOrEqual(lines(english), SettingsLeftPanelView.descriptionLines, "en \(id): \(english)")
            guard let key = keys[english] else {
                XCTFail("no key of the catalog shows the description of \(id): \(english)")
                continue
            }
            for (language, bundle) in bundles where !excusedLongTexts.contains("\(language) \(id)") {
                let text = bundle.localizedString(forKey: key, value: "\u{0}", table: nil)
                XCTAssertNotEqual(text, "\u{0}", "\(language) has no text for the description of \(id)")
                XCTAssertLessThanOrEqual(lines(text), SettingsLeftPanelView.descriptionLines, "\(language) \(id): \(text)")
                measured += 1
            }
        }

        XCTAssertGreaterThan(measured, 900, "the descriptions measured, of \(all.count) in seven languages")
    }

    /// Lines the panel's label needs for a text at its full width, as `test_everyDescriptionFitsThePanel` measures.
    @MainActor
    private func lines(_ text: String) -> Int {
        let label = UILabel()
        label.font = SettingsLeftPanelView.descriptionFont
        label.numberOfLines = 0
        label.text = text
        let height = label.sizeThatFits(CGSize(width: SettingsLeftPanelView.width, height: .greatestFiniteMagnitude)).height
        return Int((height / label.font.lineHeight).rounded())
    }

    /// Every string in the Apple TV app's catalogs has every language. The catalogs are read
    /// from the source tree, beside this file.
    ///
    /// Fails after a merge that brought a string with no translation: `python3
    /// Scripts/translate.py --missing <language>` prints what is to be translated, the answers go
    /// in `Scripts/translations/<language>.json`, and `python3 Scripts/translate.py` writes them.
    /// It does not see a string the code shows that no catalog holds yet: `python3
    /// Scripts/translate.py --check --built <a build's folder>` does, and the TestFlight script
    /// runs that.
    func test_everyStringInTheCatalogs_hasEveryLanguage() throws {
        var lacking: [String] = []

        for catalog in ["Remedia/Localizable.xcstrings", "Remedia/InfoPlist.xcstrings", "TopShelfExtension/Localizable.xcstrings"] {
            let data = try Data(contentsOf: root.appendingPathComponent(catalog))
            let read = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let entries = try XCTUnwrap(read["strings"] as? [String: [String: Any]])
            XCTAssertFalse(entries.isEmpty, catalog)
            for (key, entry) in entries {
                let shown = entry["localizations"] as? [String: Any] ?? [:]
                lacking += languages.filter { shown[$0] == nil }.map { "\(catalog): no \($0) for \(key)" }
            }
        }

        XCTAssertTrue(lacking.isEmpty, "\(lacking.count) without a language, the first: \(lacking.sorted().prefix(5))")
    }
}
