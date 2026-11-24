// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  SettingsDescriptorLengthTests.swift
//  RemediaTests
//
//  Every Settings explainer fits the panel's line limit, in every language.
//

import XCTest
@testable import Remedia

@MainActor
final class SettingsDescriptorLengthTests: XCTestCase {
    /// Greek translations that still run over, waiting on their translator, and the German of
    /// Send Diagnostics, whose row is hidden (`RemediaScope.backend`).
    private static let knownOverflow: Set<String> = [
        "el autoSkipAds", "el generatedSubtitles", "el instantResume", "de sendDiagnostics"
    ]

    /// Lines the panel's label needs for `text` at full width.
    private func lines(_ text: String) -> Int {
        let label = UILabel()
        label.font = SettingsLeftPanelView.descriptionFont
        label.numberOfLines = 0
        label.text = text
        let height = label.sizeThatFits(CGSize(width: SettingsLeftPanelView.width, height: .greatestFiniteMagnitude)).height
        return Int((height / label.font.lineHeight).rounded())
    }

    /// The `lang` text for an English description.
    private func translation(of english: String, in bundle: Bundle) -> String? {
        let miss = "\u{0}"
        let direct = bundle.localizedString(forKey: english, value: miss, table: nil)
        return direct == miss ? nil : direct
    }

    func test_everyDescriptionFitsThePanel() throws {
        let limit = SettingsLeftPanelView.descriptionLines
        let languages = Bundle.main.localizations.filter { $0 != "Base" && $0 != "en" }
        for (id, descriptor) in SettingsDescriptorStore.descriptors {
            XCTAssertLessThanOrEqual(lines(descriptor.description), limit, "en \(id)")
            for lang in languages {
                guard let path = Bundle.main.path(forResource: lang, ofType: "lproj"),
                      let bundle = Bundle(path: path),
                      let text = translation(of: descriptor.description, in: bundle),
                      !Self.knownOverflow.contains("\(lang) \(id)") else { continue }
                XCTAssertLessThanOrEqual(lines(text), limit, "\(lang) \(id): \(text)")
            }
        }
    }
}
