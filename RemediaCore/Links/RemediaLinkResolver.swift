// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2026 Bain Gurley

import Foundation

/// Turns a `remedia://` link into the item it names, on whichever signed-in server owns it.
enum RemediaLinkResolver {
    /// Any app can open a link and the key goes into a server path: letters and digits only.
    static func isSafe(_ link: RemediaLink) -> Bool {
        link.ratingKey.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// The server a link names, nil when it names none that is signed in.
    @MainActor
    static func provider(for link: RemediaLink, in browse: BrowseStore) -> (any MediaProvider)? {
        guard let server = link.server, MediaProviderKind(providerID: server) != nil else { return nil }
        return browse.provider(for: server)
    }

    @MainActor
    static func item(for link: RemediaLink, in browse: BrowseStore) async -> MediaItem? {
        guard isSafe(link), let provider = provider(for: link, in: browse) else { return nil }
        return try? await provider.fullDetail(for: MediaItemRef(providerID: provider.id, itemID: link.ratingKey)).item
    }
}
