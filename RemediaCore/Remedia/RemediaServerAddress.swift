// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaServerAddress.swift
//  Remedia
//
//  The address typed into the Jellyfin sign-in form. The inherited `sanitizeURL` gives an address
//  typed without a scheme `http://`, so a password and then a token crossed the internet in
//  the clear for anyone who typed `jellyfin.example.com`. Here it is `https://`, unless the
//  server is on the home network, where plain http is what a Jellyfin server speaks.
//

import Foundation

nonisolated enum RemediaServerAddress {
    /// `typed` as a URL, cleaned up as `sanitizeURL` does. `http://` typed in full is the user's
    /// choice and stays. Without it (no scheme, or one a TV keyboard garbled into http) the
    /// address is https, unless its server is on the home network by the app's own test
    /// (`ServerLocation`: a private address, a `.local` name) or its name has no dot.
    static func url(typed: String) -> URL? {
        let address = sanitizeURL(mendingSchemeMarks(typed))
        let typedHTTP = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("http://")
        guard !typedHTTP, address.hasPrefix("http://"), let host = URLComponents(string: address)?.host else {
            return URL(string: address)
        }
        let atHome = ServerLocation.classify(address) == .local || isBareName(host)
        return URL(string: atHome ? address : "https" + address.dropFirst("http".count))
    }

    /// The server is on the home network, by the test `url(typed:)` uses.
    static func isAtHome(_ url: URL) -> Bool {
        ServerLocation.classify(url) == .local || url.host().map(isBareName) == true
    }

    /// A name without a dot, as a machine on the home network has. Not an address.
    private static func isBareName(_ host: String) -> Bool {
        !(host.contains(".") || host.contains(":"))
    }

    /// `sanitizeURL` mends a scheme's letters (`htpp://`). Its marks slip sooner: on the Apple TV's
    /// keyboard they are on a page of their own, ":" beside ";" and "/" between "|" and "\", and
    /// moving up to them from the page's button lands on "\" (tvOS 27.2, in the simulator). So
    /// whatever run of those marks follows http or https is read as "://". `http:\\nas:5055`
    /// was otherwise a machine named http, and the form said nobody answered.
    private static func mendingSchemeMarks(_ typed: String) -> String {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let slipped = text.range(of: #"^https?[:;/\\|]+"#, options: [.regularExpression, .caseInsensitive]) else {
            return typed
        }
        return "\(text[slipped].prefix(while: \.isLetter))://\(text[slipped.upperBound...])"
    }
}
