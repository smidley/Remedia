// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSyncRow.swift
//  Remedia
//
//  Settings' iCloud Sync row, telling the truth. The inherited row reads what iCloud last answered
//  (`CloudSync.status`), and iCloud is only asked once the switch is on. So the row still said
//  Off after the press that switched it on, and the press after that switched it off again. And
//  when iCloud would not take the record of sign-ins, the row went on saying On.
//
//  The row here says the switch's own state at once (`value`), is redrawn when iCloud answers
//  (`follow`, one marked line in `SettingsPageViewController.viewDidLoad`), and says "On,
//  Settings Only" while iCloud refuses the sign-ins (`RemediaSyncReport`). It stands in for
//  the inherited row where `SettingsContent.remediaRows` builds a page.
//
//  A profile with limits has no such row, and its Sign Out is not asked about the other devices
//  (`reachesOtherDevices`, with one marked line in `JellyfinSettingsContent.swift`).
//

import Combine
import UIKit

@MainActor
enum RemediaSyncRow {
    private static var sync: CloudSync { RemediaCloud.sync }

    static func row(_ row: SettingsRowItem) -> SettingsRowItem {
        SettingsRowItem(id: row.id, verbatim: row.title, kind: .cycle(value: { value }, next: toggle))
    }

    static var value: String {
        value(enabled: sync.isEnabled, status: sync.status, signIns: RemediaSyncReport.shared.signIns)
    }

    /// What the row says. `status` is `.off` from the press until iCloud has answered.
    static func value(enabled: Bool, status: CloudSyncStatus, signIns: RemediaSyncReport.SignIns) -> String {
        guard enabled else { return String(localized: "Off") }
        if status == .noAccount { return String(localized: "Sign in to iCloud on this device") }
        if case .refused = signIns { return String(localized: "On, Settings Only") }
        return String(localized: "On")
    }

    static func toggle() {
        // Asked again at the press: the page may have built this row before the server said the user's limits.
        guard reachesOtherDevices else { return }
        // What an earlier look at iCloud came to says nothing of the next one.
        RemediaSyncReport.shared.forget()
        sync.setEnabled(!sync.isEnabled)
    }

    /// Whether whoever is watching may decide for the other Apple TVs: switch iCloud Sync, or
    /// sign every device out. Not a profile with limits. Such a profile has
    /// Settings where every saved user has limits. A user the server has said nothing of is held
    /// the same way, until it has. With nobody signed in there is no profile to hold: an Apple TV
    /// that shows Live TV with no user, having a Live TV source of its own, has the row. It is
    /// asked as a page builds its rows and again at each press, since the limits can come between.
    static var reachesOtherDevices: Bool { !RemediaProfiles.activeHasLimits }

    /// Whether Sign Out asks "this device only, or every device": the sign-in is one iCloud
    /// shares, and whoever is watching may decide for the other devices. "All Devices" signs out
    /// every Apple TV that has iCloud Sync on, and each then forgets its saved users and PINs. A
    /// profile with limits is not asked, so its Sign Out takes the branch for a sign-in nothing
    /// shares, a sign-out with no scope: this Apple TV's alone. iCloud's record is left as it is,
    /// and a token that iCloud ever shared is not ended: another Apple TV may hold it.
    static func signOutAsksAboutOtherDevices(of accountID: String) -> Bool {
        sync.isSynced(accountID: accountID) && reachesOtherDevices
    }

    /// Calls `redraw` when what the row says may have changed: iCloud answers after the press.
    static func follow(_ redraw: @escaping () -> Void) -> AnyCancellable {
        sync.$status.dropFirst().map { _ in () }
            .merge(with: RemediaSyncReport.shared.$signIns.dropFirst().map { _ in () })
            // A published value is announced before it is set: redraw once it is.
            .receive(on: DispatchQueue.main)
            .sink { redraw() }
    }
}
