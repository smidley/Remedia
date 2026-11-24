// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrSettings.swift
//  Remedia
//
//  Settings, Seerr: one row on the top page, and a page that asks for the server's address
//  and nothing else. The app signs in to Seerr with the Jellyfin sign-in it holds
//  (`RemediaSeerr`), so there is a password row only where that cannot be done: a Jellyfin
//  server with Quick Connect switched off, or a Seerr older than 3.4.0.
//

import UIKit

extension SettingsContent {
    /// Seerr can only be given the password here, so the form has a password row. Opening the
    /// page starts over.
    static var seerrAsksPassword = false

    /// The top page's row. It goes under the Jellyfin server's, whose sign-in it uses.
    static var seerrRow: SettingsRowItem {
        SettingsRowItem(
            id: "seerr", verbatim: "Seerr",
            kind: .navigationAction(.seerr,
                                    value: { connection(RemediaSeerr.account != nil) },
                                    prepare: {
                                        let draft = AddSourceDraft()
                                        draft.serverURL = RemediaSeerr.lastAddress ?? ""
                                        addSourceDraft = draft
                                        seerrAsksPassword = false
                                    }))
    }

    /// The Seerr page: the connection, or the form that makes one.
    static var seerr: [SettingsRowItem] {
        if let account = RemediaSeerr.account {
            return [
                SettingsRowItem(id: "seerrServerInfo", title: "Server", kind: .info(value: { account.host })),
                SettingsRowItem(id: "seerrUserInfo", title: "User", kind: .info(value: { account.userName })),
                SettingsRowItem(id: "seerrSignOut", title: "Sign Out",
                                kind: .action(destructive: true, handler: { vc in signOutOfSeerr(on: vc) })),
            ]
        }

        let draft = addSourceDraft ?? AddSourceDraft()
        addSourceDraft = draft
        var steps = [
            EntryStep(id: "seerrURL", title: "Server Address",
                      message: "Enter your Seerr server's address, with its port, for example http://192.168.1.100:5055.",
                      placeholder: "Required", keyboard: .URL, contentType: .URL,
                      value: { draft.serverURL }, set: { draft.serverURL = $0; draft.status = .idle }),
        ]
        if seerrAsksPassword {
            // Not required: a Jellyfin user can have no password.
            steps.append(EntryStep(
                id: "seerrPassword", title: "Jellyfin Password",
                message: "Enter the password of your Jellyfin user. It is used once and not kept.",
                placeholder: "None", keyboard: .asciiCapable, contentType: .password, isSecure: true,
                value: { draft.password }, set: { draft.password = $0; draft.status = .idle }))
        }
        return steps.map(\.row) + [
            SettingsRowItem(id: "seerrConnect",
                            title: draft.status == .checking ? "Connecting…" : "Connect",
                            kind: .action(destructive: false, handler: { vc in connectToSeerr(draft, on: vc) })),
        ]
    }

    /// The page shows the connection once it is made, so it stays where it is.
    private static func connectToSeerr(_ draft: AddSourceDraft, on vc: UIViewController) {
        guard draft.status != .checking else { return }
        let page = vc as? SettingsPageViewController
        guard !draft.serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            fail(draft, page: page, title: String(localized: "Couldn't Connect"),
                 message: String(localized: "Enter your Seerr server's address."))
            return
        }
        draft.status = .checking
        page?.reloadRows()

        Task { @MainActor [weak page] in
            do {
                _ = try await RemediaSeerr.connect(typed: draft.serverURL, password: seerrAsksPassword ? draft.password : nil)
                draft.password = ""
                draft.status = .idle
                seerrAsksPassword = false
                page?.reloadRows()
            } catch RemediaSeerrError.needsPassword {
                seerrAsksPassword = true
                fail(draft, page: page, title: String(localized: "Jellyfin Password Needed"),
                     message: seerrWording(for: RemediaSeerrError.needsPassword))
            } catch {
                fail(draft, page: page, title: String(localized: "Couldn't Connect"), message: seerrWording(for: error))
            }
        }
    }

    /// Sign Out is the page's one row that takes focus, so it asks first.
    private static func signOutOfSeerr(on vc: UIViewController) {
        let page = vc as? SettingsPageViewController
        vc.present(ConfirmationPopupViewController(
            title: String(localized: "Sign Out of Seerr?"),
            message: String(localized: "This Apple TV forgets the Seerr server. What you have requested stays in Seerr."),
            confirmTitle: String(localized: "Sign Out"), destructive: true,
            onConfirm: { [weak page] in
                // The page changes at once. Seerr is told without waiting: it may be gone.
                RemediaSeerr.signOut()
                addSourceDraft = AddSourceDraft()
                seerrAsksPassword = false
                page?.reloadRows()
            }), animated: true)
    }

    /// Why connecting did not work, in a sentence or two.
    static func seerrWording(for error: Error) -> String {
        switch error as? RemediaSeerrError {
        case .unreachable:
            String(localized: "No server answered at that address. Check the address, and that this Apple TV can reach it.")
        case .untrustedCertificate:
            String(localized: "That server's certificate isn't one this Apple TV trusts.")
        case .notSeerr:
            String(localized: "That address didn't answer as a Seerr server. Check the address and its port. Seerr's is usually 5055.")
        case .notSetUp:
            String(localized: "This Seerr server isn't set up yet. Finish its setup in a browser, then connect here.")
        case .notJellyfin:
            String(localized: "This Seerr server isn't linked to a Jellyfin server, so your Jellyfin sign-in can't be used with it.")
        case .otherJellyfin:
            String(localized: "This Seerr server is linked to a different Jellyfin server than the one you are signed in to here.")
        case .signInOff:
            String(localized: "Jellyfin sign-in is switched off on this Seerr server. Its admin can switch it on in Seerr's settings, under Users.")
        case .jellyfinUnreachable:
            String(localized: "Your Jellyfin server didn't answer, and Seerr signs you in through it. Try again in a moment.")
        case .needsPassword:
            String(localized: "Seerr needs your Jellyfin password to sign you in. Enter it and choose Connect again. It is used once and not kept.")
        case .wrongPassword:
            String(localized: "Seerr didn't accept that password.")
        case .refused:
            String(localized: "Seerr turned the sign-in down. Its admin may need to add your account first.")
        case .signedOut:
            String(localized: "Your Jellyfin server no longer takes this Apple TV's sign-in. Sign in to it again, then connect here.")
        case .failed(let status):
            String(localized: "Seerr answered with an error (\(status)). Try again in a moment.")
        case nil:
            String(localized: "Something went wrong. Try again in a moment.")
        }
    }
}

// MARK: - Seerr's own mark

/// The Seerr page's tile shows Seerr's mark, where another page shows a system symbol. The
/// picture is `os_icon.svg` of github.com/seerr-team/seerr/tree/develop/public,
/// unchanged, in the image catalog. Seerr is under the MIT License,
/// which asks that its notice go with every copy: it is on the legal screen.
enum RemediaSeerrMark {
    /// What `pageInfo` names as the Seerr page's icon. No system symbol has this name.
    static let name = "SeerrMark"
    /// The width a page's symbol has in the tile.
    static let side: CGFloat = 240

    /// A picture from the catalog, as the tile shows it. The catalog keeps the drawing itself,
    /// so it is sharp at this size.
    static func tile(_ name: String) -> UIImage? {
        guard let picture = UIImage(named: name) else { return nil }
        let size = CGSize(width: side, height: side)
        return UIGraphicsImageRenderer(size: size).image { _ in picture.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// What the legal screen carries for Seerr: the notice for its mark. Whose the logos are is
    /// said at the top of that screen, above TMDB's mark (`OpenSourceLicenses`).
    static let notices = [notice]

    static let notice = OpenSourceLicenses.Entry(
        name: "Seerr logo",
        summary: "Seerr's logo, unchanged, shown on the Seerr page in Settings. The list of networks behind Home's Networks row began as the one on Seerr's Discover page. Both under the MIT License. Source: https://github.com/seerr-team/seerr",
        licenseText: #"""
        MIT License

        Copyright (c) 2020 sct

        Permission is hereby granted, free of charge, to any person obtaining a copy
        of this software and associated documentation files (the "Software"), to deal
        in the Software without restriction, including without limitation the rights
        to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
        copies of the Software, and to permit persons to whom the Software is
        furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all
        copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
        IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
        FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
        AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
        LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
        OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
        SOFTWARE.
        """#)
}
