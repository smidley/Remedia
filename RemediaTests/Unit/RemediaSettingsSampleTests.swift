// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia

/// What Settings' left panel draws while a row with a sample has focus: a small sketch of the
/// screen the row changes, drawn as the row's value says, with the part the row sets lit.
@MainActor
final class RemediaSettingsSampleTests: XCTestCase {
    private let keys = [
        "showLibraryHero", "showLibraryRecentRows",
        RemediaLibrarySwitch.moviesContinueWatching.key, RemediaLibrarySwitch.showsContinueWatching.key,
        RemediaLibrarySwitch.moviesCollectionsRow.key, RemediaLibrarySwitch.showsPosters.key,
        SkipInterval.storageKey, SkipInterval.backStorageKey, AutoplayCountdown.storageKey, CreditsBehavior.storageKey,
        RemediaNewTitleCards.settingKey,
    ]
    private var sidebar: (Bool, Bool, Bool) = (true, true, true)

    override func setUp() async throws {
        try await super.setUp()
        sidebar = (RemediaSidebarSwitch.collections.isOn, RemediaSidebarSwitch.timeMachine.isOn, RemediaJourneyPlace.shared.inSidebar)
    }

    override func tearDown() async throws {
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        RemediaSidebarSwitch.collections.isOn = sidebar.0
        RemediaSidebarSwitch.timeMachine.isOn = sidebar.1
        RemediaJourneyPlace.shared.inSidebar = sidebar.2
        RemediaMotion.isReduced = { UIAccessibility.isReduceMotionEnabled }
        try await super.tearDown()
    }

    private func parts(_ id: String) -> [String] { (RemediaSettingsSample.shapes(for: id) ?? []).compactMap(\.part) }
    private func symbols(_ id: String) -> [String] {
        (RemediaSettingsSample.shapes(for: id) ?? []).compactMap { if case .symbol(let name) = $0.look { name } else { nil } }
    }

    func test_everyRowWithASample_drawsSomething_andOnlyThose() {
        for id in RemediaSettingsSample.rowIDs {
            XCTAssertFalse(RemediaSettingsSample.shapes(for: id)?.isEmpty ?? true, id)
        }
        XCTAssertNil(RemediaSettingsSample.shapes(for: "audioLanguage"))
        XCTAssertNil(RemediaSettingsSample.shapes(for: RemediaPosterViewPreview.rowID), "Poster View keeps its own sample")
    }

    func test_whatARowSets_isOnTheSketch_withEveryRowOn() {
        RemediaLibrarySwitch.allCases.forEach { $0.set(true) }
        UserDefaults.standard.set(true, forKey: "showLibraryHero")
        UserDefaults.standard.set(true, forKey: "showLibraryRecentRows")
        RemediaNewTitleCards.isSwitchedOn = true
        let canvas = CGRect(origin: .zero, size: RemediaSettingsSample.canvas)
        for id in RemediaSettingsSample.rowIDs {
            for shape in RemediaSettingsSample.shapes(for: id) ?? [] where shape.lit {
                XCTAssertTrue(canvas.contains(shape.frame), "\(id): \(shape.frame)")
            }
        }
    }

    func test_everySymbolASample_draws_isOneTheSystemHas() {
        let ids = RemediaSettingsSample.rowIDs + SkipInterval.allCases.flatMap { ["si_\($0.rawValue)", "sbi_\($0.rawValue)"] }
            + AutoplayCountdown.allCases.map { "ac_\($0.rawValue)" }
        for id in ids { for name in symbols(id) { XCTAssertNotNil(UIImage(systemName: name), "\(id): \(name)") } }
    }

    func test_aLibrarySwitch_takesItsRowOffTheSketch_andLightsItWhileOn() {
        let cw = RemediaLibrarySwitch.moviesContinueWatching
        cw.set(false)
        XCTAssertFalse(parts("moviesContinueWatching").contains("moviesContinueWatching"))
        cw.set(true)
        let lit = RemediaSettingsSample.shapes(for: "moviesContinueWatching")?.filter(\.lit) ?? []
        XCTAssertFalse(lit.isEmpty)
        XCTAssertTrue(lit.allSatisfy { $0.part == "moviesContinueWatching" })

        RemediaLibrarySwitch.moviesCollectionsRow.set(false)
        XCTAssertFalse(parts("moviesCollectionsRow").contains("moviesCollectionsRow"))
        UserDefaults.standard.set(false, forKey: "showLibraryHero")
        XCTAssertFalse(parts("libraryHero").contains("libraryHero"))
        UserDefaults.standard.set(true, forKey: "showLibraryHero")
        XCTAssertTrue(parts("libraryHero").contains("libraryHero"))
    }

    func test_theSidebarSketch_listsOnlyTheRowsThatAreOn() {
        RemediaSidebarSwitch.timeMachine.isOn = false
        XCTAssertFalse(parts("timeMachineInSidebar").contains("timeMachineInSidebar"))
        XCTAssertTrue(parts("timeMachineInSidebar").contains("collectionsInSidebar"))
        RemediaJourneyPlace.shared.inSidebar = true
        XCTAssertTrue(parts("journeysInSidebar").contains("journeysInSidebar"))
    }

    func test_subtitles_showWhereTheModeSays() {
        XCTAssertEqual(parts("sm_off").filter { $0 == "caption" }.count, 0)
        XCTAssertEqual(parts("sm_always").filter { $0 == "caption" }.count, 2, "both the home language and another")
        XCTAssertEqual(parts("sm_foreignAudio").filter { $0 == "caption" }.count, 1, "another language only")
    }

    func test_theSkipSketch_showsTheLengthsSet_orTheOptionInFocus() {
        XCTAssertTrue(symbols("si_60").contains("goforward.60"))
        XCTAssertTrue(symbols("sbi_5").contains("gobackward.5"))
        UserDefaults.standard.set(15, forKey: SkipInterval.storageKey)
        XCTAssertTrue(symbols("skipLength").contains("goforward.15"))
        XCTAssertTrue(symbols("skipLength").contains("gobackward.15"), "back follows forward until it is set")
    }

    func test_upNext_followsTheCountdown_andTheCreditsSetting() {
        XCTAssertTrue(symbols("ac_10").contains("10.circle"))
        XCTAssertFalse(symbols("ac_0").contains { $0.hasSuffix(".circle") })
        CreditsBehavior.set(.nothing)
        XCTAssertFalse(parts("atTheCredits").contains("upNext"))
        CreditsBehavior.set(.upNext)
        XCTAssertTrue(parts("atTheCredits").contains("upNext"))
    }

    func test_newTitleCards_showACardOnlyWhileOn() {
        RemediaNewTitleCards.isSwitchedOn = false
        XCTAssertFalse(parts("newTitleCards").contains("newTitleCards"))
        RemediaNewTitleCards.isSwitchedOn = true
        XCTAssertTrue(parts("newTitleCards").contains("newTitleCards"))
    }

    // MARK: - The panel

    private func panel() -> SettingsLeftPanelView {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let panel = SettingsLeftPanelView(frame: CGRect(x: 90, y: 180, width: SettingsLeftPanelView.width, height: 654))
        window.addSubview(panel)
        window.isHidden = false
        addTeardownBlock { window.isHidden = true }
        return panel
    }

    func test_thePanel_showsTheSketch_forARowWithOne_andThePageIconOtherwise() {
        let panel = panel()
        panel.show(id: "moviesContinueWatching")
        XCTAssertFalse(panel.remediaSample.isHidden)
        XCTAssertTrue(panel.remediaPosterPreview.isHidden)
        panel.show(id: "audioLanguage")
        XCTAssertTrue(panel.remediaSample.isHidden)
        panel.show(id: RemediaPosterViewPreview.rowID)
        XCTAssertTrue(panel.remediaSample.isHidden)
        XCTAssertFalse(panel.remediaPosterPreview.isHidden)
    }

    func test_theSketch_followsTheValue_underTheRemote() {
        RemediaMotion.isReduced = { true }
        let panel = panel()
        RemediaLibrarySwitch.moviesContinueWatching.set(false)
        panel.show(id: "moviesContinueWatching")
        XCTAssertFalse(panel.remediaSample.shown.contains { $0.part == "moviesContinueWatching" })
        RemediaLibrarySwitch.moviesContinueWatching.set(true)
        let drawn = expectation(for: NSPredicate { _, _ in panel.remediaSample.shown.contains { $0.part == "moviesContinueWatching" } },
                                evaluatedWith: nil)
        wait(for: [drawn], timeout: 2)
    }

    func test_aChangedValue_movesTheShapesThatStay_andFadesOnlyTheOnesThatComeOrGo() {
        RemediaMotion.isReduced = { false }
        RemediaSidebarSwitch.collections.isOn = true
        RemediaJourneyPlace.shared.inSidebar = true
        let panel = panel()
        panel.show(id: "journeysInSidebar")
        panel.remediaSample.isHidden = false
        let sample = panel.remediaSample
        let gear = sample.drawn.first { $0.key.contains("gearshape") }?.value
        let journeys = sample.drawn.filter { $0.key.contains("journeysInSidebar") }.map(\.value)
        XCTAssertNotNil(gear)
        XCTAssertFalse(journeys.isEmpty)

        RemediaJourneyPlace.shared.inSidebar = false
        let deadline = Date().addingTimeInterval(2)
        while sample.drawn.keys.contains(where: { $0.contains("journeysInSidebar") }), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertTrue(sample.drawn.first { $0.key.contains("gearshape") }?.value === gear, "a shape that stays is the same view, moved")
        XCTAssertNotNil(gear?.layer.animation(forKey: "position"), "and it glides to its new place")
        for view in journeys {
            XCTAssertNotNil(view.superview, "a shape that leaves stays on screen while it fades")
            XCTAssertNotNil(view.layer.animation(forKey: "opacity"))
        }
    }

    func test_focusBetweenTwoSketchedRows_doesNotDissolveThePanel() {
        RemediaMotion.isReduced = { false }
        let panel = panel()
        panel.show(id: "moviesContinueWatching")
        panel.layer.removeAllAnimations()
        panel.show(id: "recentRows")
        XCTAssertNil(panel.layer.animation(forKey: kCATransition), "the sketch moves its own shapes")
    }
}
