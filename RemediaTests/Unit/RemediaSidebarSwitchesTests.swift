// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia

/// The switches that say which rows stand under a movie library in the sidebar: Collections in
/// Sidebar and Time Machine in Sidebar, beside Journeys in Sidebar. What the app's own sidebar does
/// with them is in `RemediaScopeTests`, beside the tests of those rows.
@MainActor
final class RemediaSidebarSwitchesTests: XCTestCase {
    private let switches = [RemediaSidebarSwitch.collections, RemediaSidebarSwitch.timeMachine]

    override func tearDown() async throws {
        for one in switches {
            one.isOn = true
            UserDefaults.standard.removeObject(forKey: one.key)
        }
        try await super.tearDown()
    }

    func test_eachSwitch_isOnAsTheAppComes_isKeptUnderItsKey_andStaysOnThisAppleTV() throws {
        XCTAssertEqual(switches.map(\.key), ["remediaCollectionsInSidebar", "remediaTimeMachineInSidebar"])
        let name = "remedia-sidebar-switches-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        for key in switches.map(\.key) {
            let one = RemediaSidebarSwitch(key: key, defaults: defaults)
            XCTAssertTrue(one.isOn, "\(key): on unless switched off")
            XCTAssertNil(defaults.object(forKey: key), "\(key): nothing is written until it is switched")
            one.isOn = false
            XCTAssertEqual(defaults.object(forKey: key) as? Bool, false, "\(key): kept")
            XCTAssertFalse(RemediaSidebarSwitch(key: key, defaults: defaults).isOn, "\(key): still off when the app starts again")
            XCTAssertFalse(SyncCatalog.isSynced(key), "\(key): iCloud does not carry it")
        }
    }

    /// The app's Jellyfin sign-in is as it was again when the test ends.
    private func signInPutBack() {
        let was = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            if let was { UserDefaults.standard.set(was, forKey: JellyfinSession.accountKey) }
            else { UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey) }
        }
    }

    /// Signed in to a Jellyfin server, as far as Settings can tell: Appearance has the switches only then.
    private func signIn() throws {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "sidebar-switches-test",
                                              serverName: "Den", userID: "u1", userName: "viewer")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
    }

    private func views<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    /// Settings, Appearance lists the three switches in the sidebar's own order, each with its words for
    /// the left panel, and each row sets its own switch. The rows are a Jellyfin server's, so with none
    /// signed in there are no switches.
    func test_settingsAppearance_hasTheSwitches_inTheSidebarsOrder_withAJellyfinSignIn_andTheirWords() throws {
        signInPutBack()
        let ids = ["collectionsInSidebar", "timeMachineInSidebar"]
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        XCTAssertFalse(SettingsContent.remediaRows(for: .appearance).contains { ids.contains($0.id) }, "no server, no rows to switch")

        try signIn()
        let rows = SettingsContent.remediaRows(for: .appearance)
        let first = try XCTUnwrap(rows.firstIndex { $0.id == "collectionsInSidebar" }, "Appearance lists the row: \(rows.map(\.id))")
        XCTAssertEqual(rows[(first - 1)...].prefix(4).map(\.id), ["newTitleCards"] + ids + ["journeysInSidebar"],
                       "after New Title Cards, in the order the rows stand under a library")
        XCTAssertEqual(rows[first...].prefix(2).map(\.title), ["Collections in Sidebar", "Time Machine in Sidebar"])
        for (row, its) in zip(rows[first...], switches) {
            XCTAssertNotNil(SettingsDescriptorStore.remediaDescriptor(for: row.id), "\(row.id): the left panel says what it does")
            guard case .toggle(let get, let set, _) = row.kind else { XCTFail("\(row.id) is a switch"); continue }
            XCTAssertTrue(get(), "\(row.id): on unless switched off")
            set(false)
            XCTAssertFalse(its.isOn, "\(row.id) sets its own switch")
            XCTAssertEqual(switches.filter(\.isOn).count, 1, "\(row.id) sets no other")
            XCTAssertFalse(get())
            set(true)
        }
    }

    /// A row of Settings shows its name on one line, and cuts it where the row has no room for it beside
    /// On or Off. The three switches' names fit their rows either way, in every language the app carries:
    /// Off is a long word in some, and so is the Time Machine's name.
    func test_theSwitchesNames_fitTheirRows_inEveryLanguage() async throws {
        signInPutBack()
        try signIn()
        let settings = SettingsContainerViewController(rootPage: .appearance)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = settings
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
        }
        // One of the page's own rows, as wide as the page lays its rows out.
        func row() -> SettingsCell? {
            settings.view.layoutIfNeeded()
            return views(SettingsCell.self, in: settings.view).first { row in
                views(UILabel.self, in: row).contains { $0.text == "Journeys in Sidebar" }
            }
        }
        let end = ContinuousClock.now + .seconds(5)
        while row() == nil, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(20)) }
        let cell = try XCTUnwrap(row(), "Appearance shows the row")
        func fits(_ name: String, beside value: String) -> Bool {
            cell.configure(title: name, value: value, showsChevron: false, destructive: false)
            cell.layoutIfNeeded()
            guard let label = views(UILabel.self, in: cell).first(where: { $0.text == name }) else { return false }
            return label.bounds.width >= label.intrinsicContentSize.width
        }
        XCTAssertFalse(fits(String(repeating: "Time Machine ", count: 6), beside: "Off"), "premise: a name the row has no room for is found cut")

        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        for language in languages {
            // English is the catalog's key: the built app holds no entry for it.
            let bundle = language == "en" ? nil : try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            func shown(_ english: String) -> String { bundle?.localizedString(forKey: english, value: english, table: nil) ?? english }
            for name in ["Collections in Sidebar", "Time Machine in Sidebar", "Journeys in Sidebar"] {
                XCTAssertTrue(language == "en" || shown(name) != name, "\(language) shows the English of \(name)")
                for value in ["On", "Off"] {
                    XCTAssertTrue(fits(shown(name), beside: shown(value)), "\(language): \"\(shown(name))\" is cut beside \"\(shown(value))\"")
                }
            }
        }
    }
}
