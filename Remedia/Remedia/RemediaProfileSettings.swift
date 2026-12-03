// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfileSettings.swift
//  Remedia
//
//  The saved users on Settings, on the Jellyfin server's page: a row for each, Add User, and
//  When the App Opens, which can name one user the app opens as with no question. A user's
//  row opens a menu, and Add User a card with a code: no Settings page is added.
//

import UIKit

extension SettingsContent {
    /// The saved users: a row for each, Add User, and with two or more When the App Opens.
    static func profileRows() -> [SettingsRowItem] {
        let users = RemediaProfiles.all
        guard let watching = JellyfinSession.account?.userID, !users.isEmpty else { return [] }
        var rows = [SettingsRowItem.header("Users")]
        rows += users.map { user in
            let said = user.id == watching ? String(localized: "Watching Now") : RemediaProfilePIN.has(user.id) ? String(localized: "PIN") : nil
            return SettingsRowItem(id: "profile_\(user.id)", verbatim: user.account.userName, kind: .selectable(
                isSelected: { false }, value: { said },
                handler: { page in RemediaProfileSettings.offer(user.id, named: user.account.userName, on: page) }))
        }
        rows.append(SettingsRowItem(id: "profileAdd", title: "Add User", kind: .action(destructive: false, handler: { page in
            RemediaProfileSettings.addUser(on: page)
        })))
        if users.count > 1 {
            rows.append(SettingsRowItem(id: "profileStart", title: "When the App Opens", kind: .cycle(
                value: { RemediaProfileSettings.startTitle }, next: { RemediaProfileSettings.nextStart() })))
        }
        return rows
    }
}

/// What the rows of `SettingsContent.profileRows()` do.
@MainActor
enum RemediaProfileSettings {
    /// Asks a user's Jellyfin password on the system keyboard. A test's own takes its place.
    static var askPassword: (_ name: String, _ page: UIViewController, _ done: @escaping (String) -> Void) -> Void = { name, page, done in
        page.present(RemediaPINPadViewController.passwordEntry(for: name, onCommit: done), animated: true)
    }

    /// Asks the name of the user to add, on the system keyboard. A test's own takes its place.
    static var askName: (_ page: UIViewController, _ done: @escaping (String) -> Void) -> Void = { page, done in
        page.present(TextEntryViewController(title: String(localized: "Jellyfin User Name"), initialText: "", contentType: .username,
                                             allowsEmpty: false, onCommit: done), animated: true)
    }

    /// How often the server is asked whether the code is approved. A test's own is shorter.
    static var codeInterval: Duration = .seconds(3)

    private static func reload(_ page: UIViewController) {
        (page as? SettingsPageViewController)?.reloadRows()
    }

    private static func tell(_ title: String, _ message: String, on page: UIViewController) {
        page.present(ConfirmationPopupViewController(title: title, message: message, confirmTitle: String(localized: "OK"), cancelTitle: nil, onConfirm: {}),
                     animated: true)
    }

    // MARK: - A user's row

    fileprivate static func offer(_ userID: String, named name: String, on page: UIViewController) {
        let rows = actions(for: userID, on: page)
        guard !rows.isEmpty else { return }
        page.present(TileMenuPopupViewController(sections: [rows], header: TileMenuHeader(title: name)), animated: false)
    }

    /// What a saved user's row offers: its picture, with one user saved; its PIN; and its removal. The first user goes only with Sign Out, and whoever is watching is
    /// not removed from under itself.
    static func actions(for userID: String, on page: UIViewController) -> [TileMenuAction] {
        let users = RemediaProfiles.all
        guard let user = users.first(where: { $0.id == userID }) else { return [] }
        // With one user saved, whoever holds the remote is that user: a picture chosen here is the
        // user's own, and is set on the Jellyfin server too, behind the selector's own card for a
        // picture there that was not chosen here.
        var rows: [TileMenuAction] = []
        if users.count == 1, !RemediaProfilePictures.all.isEmpty {
            rows.append(TileMenuAction(title: "Change Picture", systemImage: "person.crop.circle") {
                page.present(RemediaProfilePictureViewController(userID: userID, sends: true) { reload(page) }, animated: true)
            })
        }
        let name = user.account.userName
        func pad(_ purpose: RemediaPINPadViewController.Purpose, then: @escaping () -> Void = {}) {
            page.present(RemediaPINPadViewController(userID: userID, purpose: purpose) { entered in
                if entered { then() }
                reload(page)
            }, animated: true)
        }
        if RemediaProfilePIN.has(userID) {
            rows.append(TileMenuAction(title: "Change PIN", systemImage: "lock.rotation") { pad(.change) })
            // The PIN itself takes it off, or with Forgot PIN the user's Jellyfin password.
            rows.append(TileMenuAction(title: "Remove PIN", systemImage: "lock.open") {
                pad(.enter) { RemediaProfilePIN.set(nil, for: userID) }
            })
        } else {
            rows.append(TileMenuAction(title: "Set PIN", systemImage: "lock") { pad(.set) })
        }
        if users.first?.id != userID, userID != JellyfinSession.account?.userID {
            rows.append(TileMenuAction(title: "Remove from This Apple TV", systemImage: "person.crop.circle.badge.minus", destructive: true) {
                page.present(ConfirmationPopupViewController(
                    title: String(localized: "Remove \(name)?"),
                    message: String(localized: "\(name) is signed out on this Apple TV, and its PIN and picture here are forgotten. The user stays on your Jellyfin server."),
                    confirmTitle: String(localized: "Remove"), destructive: true,
                    onConfirm: { Task { await remove(userID, on: page) } }), animated: true)
            })
        }
        return rows
    }

    /// Forgets a saved user here and signs it out on the server.
    static func remove(_ userID: String, on page: UIViewController) async {
        await RemediaProfiles.remove(userID)
        reload(page)
    }

    // MARK: - Add User

    /// Add User. Nobody is listed. A card shows a Quick Connect code,
    /// which whoever is being added enters in Jellyfin on a phone or computer signed in as that
    /// user. Or Use Password: the user's name and password. Where the server has Quick Connect
    /// off, the name and password are asked at once. Nobody has a shortcut, an administrator
    /// neither.
    static func addUser(on page: UIViewController) {
        let asking = CodeAttempt()
        asking.task = Task {
            var card: UIViewController?
            let before = Set(RemediaProfiles.all.map(\.id))
            do {
                let user = try await RemediaProfiles.addByCode(every: codeInterval, showCode: { code in
                    let shown = ConfirmationPopupViewController(
                        title: code,
                        message: String(localized: "Whoever is being added signs in to Jellyfin on a phone or computer, opens Settings, Quick Connect there, and enters this code."),
                        confirmTitle: String(localized: "Use Password"),
                        onConfirm: {
                            asking.task?.cancel()
                            byPassword(on: page)
                        },
                        onCancel: { asking.task?.cancel() })
                    // Whoever is added acts on a phone: a press here by mistake only closes the card.
                    shown.opensOnCancel = true
                    card = shown
                    page.present(shown, animated: true)
                    // A card anything took away asks no more. One that is leaving is gone already:
                    // it is still presented while it fades, and says Cancel only once it has.
                }, wanted: { card.map { $0.presentingViewController != nil && !$0.isBeingDismissed } == true })
                await closed(card)
                added(user, isNew: !before.contains(user.id), on: page)
            } catch where isCancellationError(error) {
                // Cancel, Menu or Use Password: each has taken the card away already.
            } catch MediaProviderError.unauthorized where card == nil {
                byPassword(on: page)   // Quick Connect is off on the server
            } catch {
                await closed(card)
                let message = card == nil ? String(localized: "Your Jellyfin server did not answer. Try again in a moment.")
                    : JellyfinSession.quickConnectFailureMessage(for: error)
                tell(String(localized: "Couldn\u{2019}t Add a User"), message, on: page)
            }
        }
    }

    /// Lets the card with the code stop the asking that put it up.
    private final class CodeAttempt {
        var task: Task<Void, Never>?
    }

    /// Takes the card with the code off the screen, and waits until it has gone: another page
    /// can then be shown at once.
    private static func closed(_ card: UIViewController?) async {
        guard let card, card.presentingViewController != nil else { return }
        await withCheckedContinuation { gone in card.dismiss(animated: true) { gone.resume() } }
    }

    /// The name of the user to add, then its password, each on the system keyboard, which a
    /// phone can type into. They go to the server once and are kept nowhere.
    static func byPassword(on page: UIViewController) {
        askName(page) { typed in
            let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            askPassword(name, page) { password in Task { await add(named: name, password: password, on: page) } }
        }
    }

    static func add(named name: String, password: String, on page: UIViewController) async {
        let before = Set(RemediaProfiles.all.map(\.id))
        do {
            let user = try await RemediaProfiles.add(named: name, password: password)
            added(user, isNew: !before.contains(user.id), on: page)
        } catch MediaProviderError.unauthorized {
            // The server answers the same to a wrong password and to a name it has not.
            tell(String(localized: "Couldn\u{2019}t Add \(name)"), String(localized: "That name or password was not accepted."), on: page)
        } catch {
            tell(String(localized: "Couldn\u{2019}t Add \(name)"), String(localized: "Your Jellyfin server did not answer. Try again in a moment."), on: page)
        }
    }

    /// A new user chooses a picture, where the app has any. The page lists the user once that is
    /// done: a list that changes under a screen on its way up loses its focus. A sign-in as a
    /// user that is here already added nobody, and says so: the page is as it was, so its rows
    /// are left alone and focus is still on Add User when the notice has gone.
    private static func added(_ user: RemediaProfiles.Profile, isNew: Bool, on page: UIViewController) {
        let name = user.account.userName
        guard isNew else {
            return tell(String(localized: "\(name) Is Already on This Apple TV"),
                        String(localized: "Nobody was added. To add someone else, enter the code in Jellyfin signed in as that user, or use that user\u{2019}s name and password."),
                        on: page)
        }
        guard !RemediaProfilePictures.all.isEmpty else { return reload(page) }
        // The user has just signed in, by a code approved as that user or by its password: the
        // picture chosen now is the user's own choice, and is set on the Jellyfin server too.
        page.present(RemediaProfilePictureViewController(userID: user.id, sends: true) { reload(page) }, animated: true)
    }

    // MARK: - When the App Opens

    /// Who the app can open as: nobody, so that it asks, then each saved user without a PIN.
    private static var starts: [String?] {
        [nil] + RemediaProfiles.all.filter { !RemediaProfilePIN.has($0.id) }.map(\.id)
    }

    static var startTitle: String {
        guard let id = RemediaProfiles.startUserID, let user = RemediaProfiles.all.first(where: { $0.id == id }) else {
            return String(localized: "Ask Who\u{2019}s Watching")
        }
        return user.account.userName
    }

    static func nextStart() {
        let all = starts
        let now = all.firstIndex(of: RemediaProfiles.startUserID) ?? 0
        RemediaProfiles.startUserID = all[(now + 1) % all.count]
    }
}
