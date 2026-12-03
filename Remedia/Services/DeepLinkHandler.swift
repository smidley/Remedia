// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  DeepLinkHandler.swift
//  Remedia
//
//  Handles deep links from Top Shelf, Siri intents, and other URL schemes
//

import Foundation
import Combine

@MainActor
final class DeepLinkHandler: ObservableObject {
    static let shared = DeepLinkHandler()

    /// A link to a server's title, resolved through its provider.
    @Published var pendingProviderLink: ProviderLink?

    struct ProviderLink: Equatable {
        let action: RemediaLink.Action
        let item: MediaItem
        let startOffset: TimeInterval?
    }

    /// The link waiting for the app to be ready. A newer link replaces it.
    private(set) var heldLink: RemediaLink?

    /// Set by the shell: true once the launch profile gate has passed, false
    /// while a profile picker or PIN prompt withholds content.
    var isShellReady = false {
        didSet { if isShellReady { deliverHeldLink(); RemediaSiri.shellIsReady(self) } }   // Remedia: what tvOS asked for waits for the shell as a link does (`RemediaSiri`)
    }

    // Seam for tests.
    var provider: (_ id: String) -> (any MediaProvider)? = { MediaProviderRegistry.shared.provider(for: $0) }

    init() {}

    // MARK: - Entry points

    func handle(url: URL) {
        guard let link = RemediaLink(url: url) else { return }
        handle(link)
    }

    @discardableResult
    func handle(_ link: RemediaLink) -> Task<Void, Never>? {
        // A link names its server; with that server not signed in there is nothing to wait for:
        // holding it would fire at the next sign-in.
        guard providerID(of: link) != nil else { return nil }
        // Any app can open a link, and the key is interpolated into a server path.
        guard link.ratingKey.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        RemediaLaunchClip.titleAskedFor()   // Remedia: a start that asks for a title does not wait behind the launch clip
        DiagLog.notice(.deepLink, "Link \(link.action) \(link.ratingKey) on \(providerID(of: link).map { String($0.prefix { $0 != ":" }) } ?? "no server"), shell ready=\(isShellReady)")
        heldLink = link
        return deliverHeldLink()
    }

    /// Sign-out: a link held behind the profile prompt must not fire for the next account.
    func dropHeldLink() { heldLink = nil }

    // MARK: - Delivery

    /// Resolves the held link once the shell is ready and its server is signed in.
    /// Until then it stays held; the shell calls this again.
    @discardableResult
    func deliverHeldLink() -> Task<Void, Never>? {
        guard isShellReady, let link = heldLink, let id = providerID(of: link) else { return nil }
        heldLink = nil
        return Task { await resolve(link, providerID: id) }
    }

    private func resolve(_ link: RemediaLink, providerID id: String) async {
        let ref = MediaItemRef(providerID: id, itemID: link.ratingKey)
        guard let provider = provider(id), let item = try? await provider.fullDetail(for: ref).item else {
            DiagLog.error(.deepLink, "Could not resolve \(link.ratingKey) on \(id.prefix { $0 != ":" })")
            return
        }
        // A profile prompt came up while fetching: hold it for the shell.
        guard isShellReady else {
            if heldLink == nil { heldLink = link }
            return
        }
        // Remedia: another user of the server was entered while fetching: the title is asked for again, as whoever is watching
        guard RemediaLinks.isSameSignIn(provider, self.provider(id)) else {
            if heldLink == nil { heldLink = link }
            deliverHeldLink()
            return
        }
        // Remedia: a profile with limits is shown the title's page, never started on it: somebody presses Play there
        let action = link.action == .play && RemediaProfiles.activeHasLimits ? RemediaLink.Action.detail : link.action
        pendingProviderLink = ProviderLink(action: action, item: item, startOffset: action == .play ? link.startOffset : nil)
    }

    /// The server a link names, when the app knows its kind.
    func providerID(of link: RemediaLink) -> String? {
        guard let server = link.server, MediaProviderKind(providerID: server) != nil else { return nil }
        return server
    }
}
