// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import AVFoundation
import UIKit
import XCTest
@testable import Remedia

/// The opening film's log line, which says how the film ran, and the switch in Settings that turns the
/// film off. The film's own behaviour (its window, the remote, the zoom, a start that asks for a
/// title) is in `RemediaScopeTests`.
@MainActor
final class RemediaLaunchFilmTests: XCTestCase {
    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: "remediaLaunchFilm")
        try await super.tearDown()
    }

    // MARK: - How the film ran

    /// The words are for a log sent from an Apple TV: the film's own time beside the time since it was
    /// told to play (a film whose clock fell behind shows there), how late the zoom began (a held main
    /// queue shows there), and how often the sound's route changed meanwhile.
    func test_theLogLinesWords_sayTheFilmsTime_theZoomsDelay_andTheRouteChanges() {
        XCTAssertEqual(RemediaLaunchClip.ran(film: 5.0, in: 5.1, zoomLate: 0.02, routeChanges: 0),
                       ": 5.0 s of film in 5.1 s, zoom 0.02 s late")
        XCTAssertEqual(RemediaLaunchClip.ran(film: 1.2, in: 1.3, zoomLate: nil, routeChanges: 0),
                       ": 1.2 s of film in 1.3 s", "a film that ended before its zoom says nothing of one")
        XCTAssertEqual(RemediaLaunchClip.ran(film: .nan, in: 0.4, zoomLate: nil, routeChanges: 2),
                       ": 0.0 s of film in 0.4 s, sound route changes: 2", "a film with no time yet has played none")
        XCTAssertEqual(RemediaLaunchClip.ran(film: .nan, in: 0.4, zoomLate: .nan, routeChanges: 0),
                       ": 0.0 s of film in 0.4 s", "and a zoom whose delay is no number is not said")
    }

    /// A film that played, zoomed and ended says all of it in its one line, measured on the film itself.
    func test_aFilmThatPlayed_saysHowItRan_inItsLogLine() async throws {
        var said: [String] = []
        let logged = RemediaLaunchClip.note
        RemediaLaunchClip.note = { said.append($0) }
        defer { RemediaLaunchClip.note = logged }

        let clip = try filmUp()
        func picture() -> AVPlayerLayer? {
            clip.screen?.rootViewController?.view.layer.sublayers?.compactMap { $0 as? AVPlayerLayer }.first
        }
        try await eventually("the film plays, and shows its picture") {
            (clip.player?.currentTime().seconds ?? 0) > 0.2 && picture()?.isReadyForDisplay == true
        }
        for _ in 1...2 { NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil) }
        try await Task.sleep(for: .milliseconds(50))
        clip.beginZoom()
        clip.end(.pressed)

        let line = try XCTUnwrap(said.first { $0.hasPrefix("Launch clip pressed") }, "the film says how it ended: \(said)")
        let ran = try XCTUnwrap(line.firstMatch(of: #/^Launch clip pressed after \d+\.\d s: (\d+\.\d) s of film in (\d+\.\d) s, zoom (-?\d+\.\d\d) s late, sound route changes: (\d+)/#),
                                "the line says how the film ran: \(line)")
        let film = try XCTUnwrap(Double(ran.1)), wall = try XCTUnwrap(Double(ran.2)), late = try XCTUnwrap(Double(ran.3))
        XCTAssertGreaterThanOrEqual(film, 0.2, "the film's own time, read while its player is still there")
        XCTAssertGreaterThanOrEqual(wall, film, "the time since it was told to play is never less than the film's own")
        XCTAssertEqual(late, film - RemediaLaunchClip.zoomStart.seconds, accuracy: 0.1, "how far from its cue the zoom began")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(Int(ran.4)), 2, "each change of the sound's route while the film was up")
    }

    // MARK: - The switch

    func test_theSwitch_isOnAsTheAppComes_isKeptUnderItsKey_andStaysOnThisAppleTV() {
        XCTAssertEqual(RemediaLaunchClip.switchKey, "remediaLaunchFilm", "a saved choice is under this key: another name loses it")
        XCTAssertTrue(RemediaLaunchClip.isSwitchedOn, "on until it is switched off")
        RemediaLaunchClip.isSwitchedOn = false
        XCTAssertEqual(UserDefaults.standard.object(forKey: "remediaLaunchFilm") as? Bool, false)
        XCTAssertFalse(RemediaLaunchClip.isSwitchedOn)
        XCTAssertFalse(SyncCatalog.isSynced("remediaLaunchFilm"), "the Apple TV's own: iCloud carries none of it")
        RemediaLaunchClip.isSwitchedOn = true
        XCTAssertTrue(RemediaLaunchClip.isSwitchedOn)
    }

    /// Switched off, a start of the app arms no film, whatever the start itself asks for.
    func test_withTheSwitchOff_aStartOfTheAppArmsNoFilm() {
        XCTAssertNil(RemediaLaunchClip.asked(by: [:], switchedOn: false))
        XCTAssertNil(RemediaLaunchClip.asked(by: ["REMEDIA_LAUNCH_CLIP": "sound"], switchedOn: false))
        XCTAssertEqual(RemediaLaunchClip.asked(by: [:], switchedOn: true), false, "premise: switched on, a simulator's start plays it, silent")

        let was = RemediaLaunchClip.current
        addTeardownBlock { @MainActor in
            RemediaLaunchClip.current?.end(.left)
            RemediaLaunchClip.current = was
        }
        RemediaLaunchClip.current = nil
        RemediaLaunchClip.isSwitchedOn = false
        RemediaLaunchClip.arm(in: [:])
        XCTAssertNil(RemediaLaunchClip.current, "switched off, the app's start arms no film")
        RemediaLaunchClip.isSwitchedOn = true
        RemediaLaunchClip.arm(in: [:])
        XCTAssertNotNil(RemediaLaunchClip.current, "premise: switched on, the same start arms one")
    }

    /// The film plays for everybody, also before anybody is signed in, so the row is there either way.
    func test_settingsAppearance_hasTheRow_withOrWithoutASignIn_andItSetsWhatAStartReads() throws {
        signInPutBack()
        for signedIn in [false, true] {
            if signedIn { try signIn() } else { UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey) }
            let rows = SettingsContent.remediaRows(for: .appearance)
            let at = try XCTUnwrap(rows.firstIndex { $0.id == "startupVideo" }, "Appearance lists the row (signed in: \(signedIn)): \(rows.map(\.id))")
            XCTAssertEqual(rows[at].title, "Startup Video")
            XCTAssertEqual(rows.dropFirst(at + 1).first?.id, "skipPreview", "in the page's first group, right before Skip Preview")
            XCTAssertNotNil(SettingsDescriptorStore.remediaDescriptor(for: "startupVideo"), "the left panel says what it does")
            guard case .toggle(let get, let set, _) = rows[at].kind else { return XCTFail("the row is a switch") }
            XCTAssertTrue(get(), "on unless switched off")
            set(false)
            XCTAssertFalse(get())
            XCTAssertNil(RemediaLaunchClip.asked(by: [:]), "the row sets what a start of the app reads")
            set(true)
            XCTAssertEqual(RemediaLaunchClip.asked(by: [:]), false, "and switches the film back on")
        }
    }

    /// A row cuts a name it has no room for beside On or Off, and the left panel shows three lines of a
    /// description. The row's name and its words fit, in every language the app carries.
    func test_theRowsName_andItsLeftPanelWords_fit_inEveryLanguage() async throws {
        let settings = SettingsContainerViewController(rootPage: .appearance)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = settings
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
        }
        // The page's own row, as wide as the page lays its rows out.
        func row() -> SettingsCell? {
            settings.view.layoutIfNeeded()
            return views(SettingsCell.self, in: settings.view).first { row in
                views(UILabel.self, in: row).contains { $0.text == "Startup Video" }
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
        func lines(_ text: String) -> Int {
            let label = UILabel()
            label.font = SettingsLeftPanelView.descriptionFont
            label.numberOfLines = 0
            label.text = text
            let height = label.sizeThatFits(CGSize(width: SettingsLeftPanelView.width, height: .greatestFiniteMagnitude)).height
            return Int((height / label.font.lineHeight).rounded())
        }
        let words = try XCTUnwrap(SettingsDescriptorStore.remediaDescriptor(for: "startupVideo")?.description, "the left panel says what the row does")
        let limit = SettingsLeftPanelView.descriptionLines
        XCTAssertFalse(fits(String(repeating: "Startup Video ", count: 6), beside: "Off"), "premise: a name the row has no room for is found cut")
        XCTAssertGreaterThan(lines(String(repeating: words + " ", count: 4)), limit, "premise: words the panel has no room for are found too long")

        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        for language in languages {
            // English is the catalog's key: the built app holds no entry for it.
            let bundle = language == "en" ? nil : try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            func shown(_ english: String) -> String { bundle?.localizedString(forKey: english, value: english, table: nil) ?? english }
            for english in ["Startup Video", words] {
                XCTAssertTrue(language == "en" || shown(english) != english, "\(language) shows the English of \"\(english)\"")
            }
            XCTAssertLessThanOrEqual(lines(shown(words)), limit, "\(language): the panel cuts \"\(shown(words))\"")
            for value in ["On", "Off"] {
                XCTAssertTrue(fits(shown("Startup Video"), beside: shown(value)), "\(language): \"\(shown("Startup Video"))\" is cut beside \"\(shown(value))\"")
            }
        }
    }

    // MARK: - Helpers

    /// The film over a window of the test's own, silent, and ended when the test ends.
    private func filmUp() throws -> RemediaLaunchClip {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        let clip = RemediaLaunchClip(sound: false, reduceMotion: { false }, soundElsewhere: { false })
        addTeardownBlock { @MainActor in
            clip.end(.left)
            window.isHidden = true
            window.rootViewController = nil
        }
        clip.appear(over: window)
        return clip
    }

    private func eventually(_ what: String, within seconds: Double = 15, _ holds: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while !holds(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(holds(), what)
    }

    /// The app's Jellyfin sign-in is as it was again when the test ends.
    private func signInPutBack() {
        let was = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            if let was { UserDefaults.standard.set(was, forKey: JellyfinSession.accountKey) }
            else { UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey) }
        }
    }

    /// Signed in to a Jellyfin server, as far as Settings can tell.
    private func signIn() throws {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "launch-film-test",
                                              serverName: "Den", userID: "u1", userName: "viewer")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
    }

    private func views<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }
}
