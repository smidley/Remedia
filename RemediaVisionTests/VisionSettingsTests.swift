// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia_Vision

/// The Settings rows the Apple TV has: each writes the key the Apple TV writes, and something on
/// the Vision Pro reads it.
@MainActor
final class VisionSettingsTests: XCTestCase {
    private let keys = [VisionSidebarOrder.storageKey, HomeRowOrder.storageKey, VisionHomeExtras.seasonalKey,
                        ContentFilterManager.Keys.profanityStrength, FilterCategory.profanity.enabledDefaultsKey]
    private var kept: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        for key in keys { kept[key] = UserDefaults.standard.object(forKey: key); UserDefaults.standard.removeObject(forKey: key) }
    }

    override func tearDown() {
        for key in keys { UserDefaults.standard.set(kept[key], forKey: key) }
        super.tearDown()
    }

    private func library(_ id: String, server: String = "jellyfin:a") -> MediaLibrary {
        MediaLibrary(id: id, providerID: server, title: id, kind: .movies)
    }

    // MARK: Sidebar order

    func test_sidebarOrder_withNothingSaved_keepsTheSidebarsOwnOrder() {
        let libraries = [library("a"), library("b"), library("c")]
        XCTAssertEqual(VisionSidebarOrder.arranged(libraries).map(\.id), ["a", "b", "c"])
    }

    func test_sidebarOrder_followsAnOrderTheAppleTVSaved_aNewLibraryAfterItsServers() {
        UserDefaults.standard.set(["#favorites", "#libraries", "jellyfin:a/c", "jellyfin:a/a", "#livetv"],
                                  forKey: VisionSidebarOrder.storageKey)
        let libraries = [library("a"), library("b"), library("c")]
        XCTAssertEqual(VisionSidebarOrder.arranged(libraries).map(\.id), ["c", "a", "b"])
    }

    func test_sidebarOrder_aMove_isSavedInTheAppleTVsList_withItsOwnRowsInPlace() {
        let libraries = [library("a"), library("b"), library("c")]
        VisionSidebarOrder.move(from: IndexSet(integer: 2), to: 0, among: libraries)
        XCTAssertEqual(VisionSidebarOrder.arranged(libraries).map(\.id), ["c", "a", "b"])
        let saved = UserDefaults.standard.stringArray(forKey: VisionSidebarOrder.storageKey) ?? []
        XCTAssertEqual(saved.first, SidebarArrangement.favorites)
        XCTAssertEqual(saved.last, SidebarArrangement.liveTV)
    }

    func test_sidebarOrder_reset_bringsTheOriginalOrderBack() {
        let libraries = [library("a"), library("b"), library("c")]
        VisionSidebarOrder.move(from: IndexSet(integer: 2), to: 0, among: libraries)
        VisionSidebarOrder.reset()
        XCTAssertEqual(VisionSidebarOrder.arranged(libraries).map(\.id), ["a", "b", "c"])
    }

    // MARK: Home rows

    func test_homeRows_aMove_isHomesSavedOrder() {
        let rows = ["one", "two", "three"].map { HomeRowEntry(id: $0, title: $0, kind: .shelf(hiddenID: $0), isOn: true) }
        VisionHomeRowsSettings.move(from: IndexSet(integer: 2), to: 0, among: rows)
        XCTAssertEqual(HomeRowOrder.savedKeys, ["three", "one", "two"])
    }

    func test_homeRows_reset_bringsHomesOrderBack_andTheSeasonalSection() {
        // The real Reset also touches Home's hidden rows, favorites and playlist pins: put the
        // app's defaults back as they were.
        let domain = Bundle.main.bundleIdentifier ?? ""
        let before = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        defer { UserDefaults.standard.setPersistentDomain(before, forName: domain) }
        HomeRowOrder.move("b", to: 0, among: ["a", "b"])
        UserDefaults.standard.set(false, forKey: VisionHomeExtras.seasonalKey)
        VisionHomeRowsSettings.reset(BrowseStore())
        XCTAssertEqual(HomeRowOrder.savedKeys, [])
        XCTAssertTrue(VisionHomeExtras.seasonalIsOn)
    }

    // MARK: Content filter

    func test_profanity_aStrength_isWhatTheFilterReads() {
        VisionContentFilterSettings.profanity = .strong
        let settings = ContentFilterManager.Settings.load()
        XCTAssertTrue(settings.isCategoryEnabled(.profanity))
        XCTAssertEqual(settings.profanityThreshold, .strong)
        XCTAssertEqual(VisionContentFilterSettings.profanity, .strong)
    }

    func test_profanity_off_switchesTheCategoryOff() {
        VisionContentFilterSettings.profanity = nil
        XCTAssertFalse(ContentFilterManager.Settings.load().isCategoryEnabled(.profanity))
        XCTAssertNil(VisionContentFilterSettings.profanity)
    }

    func test_profanity_withNothingSet_isOnAtModerate() {
        XCTAssertEqual(VisionContentFilterSettings.profanity, .moderate)
    }

    // MARK: Cache

    func test_clearAllCache_emptiesTheArtworkCache() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("settings-cache-\(UUID().uuidString).png")
        let png = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).pngData { $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) }
        try png.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await VisionArtworkCache.shared.image(for: url)
        XCTAssertNotNil(VisionArtworkCache.shared.cachedImage(for: url))
        await VisionCacheSettings.clearAll(BrowseStore())
        XCTAssertNil(VisionArtworkCache.shared.cachedImage(for: url))
    }
}
