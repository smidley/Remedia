// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import SwiftUI

extension EnvironmentValues {
    /// Opens the account sheet. The root view sets it; every tab root's avatar calls it.
    @Entry var openAccount: () -> Void = {}
    /// Shows the Downloads list. The root view sets it.
    @Entry var openDownloads: () -> Void = {}
    /// Per-tab namespace for the poster-to-detail zoom. The root sets one per NavigationStack.
    @Entry var zoomNamespace: Namespace.ID? = nil
    /// Prefix for zoom source ids, so the same item in two rows (or the hero) has distinct sources.
    @Entry var zoomScope = ""
}

extension View {
    /// The app-wide objects, passed into a sheet by hand: on a Mac the sheet's body
    /// is built before it inherits them from the presenter, and reading one crashes.
    func iosSessionObjects(_ app: AppSession) -> some View {
        environmentObject(app)
            .environmentObject(app.browse)
            .environmentObject(IOSDownloadCenter.shared)
    }
}

/// A detail push that remembers its source tile, so push and pop zoom from the tile tapped.
struct IOSDetailRoute: Hashable {
    let item: MediaItem
    let sourceID: String

    init(item: MediaItem, scope: String) {
        self.item = item
        sourceID = Self.sourceID(item, scope: scope)
    }

    static func sourceID(_ item: MediaItem, scope: String) -> String {
        let id = "\(item.ref.providerID)|\(item.ref.itemID)"
        return scope.isEmpty ? id : "\(scope)|\(id)"
    }
}

/// The avatar every tab root puts at the trailing end of its toolbar.
struct IOSAccountButton: View {
    @Environment(\.openAccount) private var openAccount
    /// Its libraries change on every Jellyfin sign-in and sign-out, which re-reads the name.
    @EnvironmentObject private var browse: BrowseStore

    var body: some View {
        Button(action: openAccount) {
            IOSAccountAvatar(url: nil, size: 34)
        }
        .accessibilityLabel("Account")
        .accessibilityValue(AccountName.current ?? "")
    }
}

/// The avatar as its own trailing toolbar item. The shared glass is hidden so the
/// circle stands alone, and the spacer keeps it out of any neighbouring button group.
struct IOSAccountToolbarItem: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) { IOSAccountButton() }
            .sharedBackgroundVisibility(.hidden)
    }
}

extension View {
    /// Registers the browse routes once at the root of a tab's NavigationStack.
    func iosDestinations() -> some View { modifier(IOSDestinations()) }

    /// Marks a tile as the source of the zoom into its detail page.
    func zoomSource(_ item: MediaItem) -> some View { modifier(IOSZoomSource(item: item)) }
}

private struct IOSDestinations: ViewModifier {
    @Environment(\.zoomNamespace) private var namespace

    func body(content: Content) -> some View {
        content
            .iosActionHost()
            .navigationDestination(for: MediaItem.self) { detail($0, sourceID: IOSDetailRoute.sourceID($0, scope: "")) }
            .navigationDestination(for: IOSDetailRoute.self) { detail($0.item, sourceID: $0.sourceID) }
            .navigationDestination(for: MediaPerson.self) { IOSPersonView(person: $0).iosActionHost() }
            .navigationDestination(for: MediaLibrary.self) { IOSLibraryPage(library: $0).iosActionHost() }
            .navigationDestination(for: IOSHubRoute.self) { IOSHubGridView(route: $0).iosActionHost() }
            .navigationDestination(for: IOSPlaylistRoute.self) { IOSPlaylistView(route: $0).iosActionHost() }
    }

    @ViewBuilder
    private func detail(_ item: MediaItem, sourceID: String) -> some View {
        if let namespace {
            IOSDetailView(item: item)
                .iosActionHost()
                .navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            IOSDetailView(item: item).iosActionHost()
        }
    }
}

private struct IOSZoomSource: ViewModifier {
    let item: MediaItem
    @Environment(\.zoomNamespace) private var namespace
    @Environment(\.zoomScope) private var scope

    func body(content: Content) -> some View {
        if let namespace {
            content.matchedTransitionSource(id: IOSDetailRoute.sourceID(item, scope: scope), in: namespace)
        } else {
            content
        }
    }
}
