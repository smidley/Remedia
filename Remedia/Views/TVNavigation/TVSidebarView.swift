// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  TVSidebarView.swift
//  Remedia
//
//  Main tvOS navigation state, hosting the UIKit shell (RootShellViewController)
//

import Combine
import SwiftUI

// MARK: - TVSidebarView

struct TVSidebarView: View {
    // Observed directly so the sidebar rebuilds when library visibility/order
    // changes in settings.
    @StateObject private var librarySettings = LibrarySettingsManager.shared
    // Remedia: the sources alone, not the whole store, so a guide update does not run the root again.
    @State private var liveTVSources = LiveTVDataStore.shared.sources
    // Other servers' libraries (sidebar sections) and sign-ins (welcome gate).
    @StateObject private var serverStore = ServerDataStore.shared
    @StateObject private var nestedNavState = NestedNavigationState()
    @StateObject private var deepLinkHandler = DeepLinkHandler.shared
    @StateObject private var nowPlayingFeed = SidebarNowPlayingFeed()
    @AppStorage("combineLiveTVSources") private var combineLiveTVSources = true
    @AppStorage("showFavoritesTab") private var showFavoritesTab = false
    @State private var selectedTab: SidebarTab = .home
    @State private var sidebarCollapseRequest = 0
    @State private var remediaCloseRequest = 0   // Remedia: each bump closes the sidebar and nothing else (the related map's Home button)
    /// The setup landing was finished. Unset, an install that already has a source counts as set up.
    @AppStorage("setupComplete") private var setupComplete = SetupLandingViewController.hasAnySource
    @State private var didApplyDebugLaunch = false

    @Namespace private var contentNamespace

    /// Home's welcome overlay stands down for any signed-in server.
    private var isSignedInToAnyServer: Bool {
        serverStore.isSignedIn
    }

    /// Some signed-in server keeps favorites. Reads `serverStore.sources` so a sign-in or
    /// sign-out re-renders the sidebar.
    private var hasFavoritesServer: Bool {
        _ = serverStore.sources
        return PersonalHomeRows.offersFavorites
    }

    /// Signing out of everything brings the setup landing back.
    private var hasAnySource: Bool {
        isSignedInToAnyServer || liveTVSources.contains { !$0.sourceType.followsServer }
    }

    /// `serverStore` is observed, so a Jellyfin sign-in re-renders the profile row.
    private var profileName: String {
        ShellSidebarModel.profileName(AccountName.serverUsers)
    }

    /// The collapsed pill sits top-left, over the guide's info bar, which puts
    /// it on top of the focused programme's poster. Hide it here rather than
    /// pushing the whole guide down to clear it.
    private var isLiveTVSelected: Bool {
        if case .liveTV = selectedTab { return true }
        return false
    }

    /// Same collision on Search: the pill sits on the left end of the system
    /// search field. The field cannot be pushed clear of it — the search
    /// controller owns that layout and restores it with its own arithmetic, so
    /// insetting it left the keyboard clipped on the way back from a result
    /// (see `SearchContainerViewController.viewDidLoad`). Hide the pill instead.
    private var isSearchSelected: Bool {
        if case .search = selectedTab { return true }
        return false
    }

    /// The sidebar's content, built from LIVE values: this view observes all
    /// the feeding stores, so any change re-renders and pushes fresh sections
    /// into the shell. The old snapshot dance existed only because the system
    /// sidebar wedged on live mutation; ours does not.
    private var shellSections: [ShellSidebarSection] {
        ShellSidebarModel.sections(
            libraries: SidebarLibrary.current(),
            liveTVSources: liveTVSources,
            combineLiveTV: combineLiveTVSources,
            showFavorites: showFavoritesTab && hasFavoritesServer,
            order: librarySettings.libraryOrder,
            hiddenKeys: librarySettings.hiddenLibraryKeys,
            profileName: profileName,
            hasMediaServer: isSignedInToAnyServer,
            playlistServers: PlaylistServer.current(visiblePlaylistProviders),
            nowPlaying: nowPlayingFeed.track)
    }

    /// Servers that get a Playlists row: those with playlists, less the rows Settings hides.
    private var visiblePlaylistProviders: Set<String> {
        Set(PlaylistServer.current(PlaylistAvailability.shared.providerIDs)
            .filter { librarySettings.isPlaylistsRowVisible(SidebarArrangement.playlists(server: $0.serverID)) }
            .map(\.providerID))
    }

    private var opensToLiveTV: Bool {
        ShellSidebarModel.opensToLiveTV(hasMediaServer: isSignedInToAnyServer, liveTVSources: liveTVSources)
    }

    private var tabSelection: Binding<SidebarTab> {
        Binding(
            get: { selectedTab },
            set: { newTab in
                // Block tab changes while in nested navigation (carousel,
                // detail view, or deep Settings sub-page).
                if nestedNavState.isNested || nestedNavState.isSettingsSubPage {
                    return
                }

                if newTab == .account {
                    RemediaProfileGate.shared.open()   // Remedia: with two Jellyfin users saved the top row opens Who's Watching
                    return  // Never store .account — selectedTab stays unchanged
                }
                selectedTab = newTab
            }
        )
    }

    /// The UIKit shell, which owns Menu-to-Home and the sidebar focus
    /// rules. Its modifiers keep the selected tab valid.
    private var shell: some View {
        RootShellHost(
            selection: tabSelection,
            interactionBlocked: nestedNavState.isNested || nestedNavState.isSettingsSubPage,
            pillSuppressed: isLiveTVSelected || isSearchSelected,
            collapseRequest: sidebarCollapseRequest,
            remediaCloseRequest: remediaCloseRequest,   // Remedia: for the related map's Home button
            // Remedia: a movie library's Collections and Time Machine rows, under the library's. With two users the top row opens Who's Watching, and a user with limits has no Settings row.
            sections: RemediaProfileGate.sidebar(RemediaCollectionsRow.added(to: shellSections)),
            content: { tab in contentViewController(for: tab) })
        .ignoresSafeArea()
        .onChange(of: selectedTab) { _, newTab in
            nestedNavState.isNested = false
        }
        // Live TV and no media server: open on Live TV, since Home is hidden.
        .onChange(of: opensToLiveTV, initial: true) { _, liveOnly in
            guard liveOnly, !isLiveTVSelected, selectedTab != .settings else { return }
            selectedTab = .liveTV(sourceId: combineLiveTVSources ? nil : liveTVSources.first?.id)
        }
        // Reset tab selection when live TV source mode changes
        .onChange(of: combineLiveTVSources) { _, combined in
            if case .liveTV = selectedTab {
                selectedTab = .liveTV(sourceId: combined ? nil : liveTVSources.first?.id)
            }
        }
        .onChange(of: serverStore.visibleLibraries) { _, libraries in
            if case .providerLibrary(let providerID, let libraryID) = selectedTab,
               !libraries.contains(where: { $0.providerID == providerID && $0.id == libraryID }) {
                selectedTab = .home
            }
            if RemediaCollectionsRow.isGone(selectedTab, from: libraries) { selectedTab = .home }   // Remedia: a Collections page goes with its library's row
        }
        .onChange(of: showFavoritesTab && hasFavoritesServer) { _, shown in
            if !shown && selectedTab == .favorites {
                selectedTab = .home
            }
        }
        // The toggle went off, or the server's last playlist went.
        .onChange(of: visiblePlaylistProviders) { _, providers in
            if case .playlists(let providerID) = selectedTab, !providers.contains(providerID) {
                selectedTab = .home
            }
        }
    }

    var body: some View {
        // Split from `shell`: the whole chain as one expression outran the
        // type checker on CI ("unable to type-check this expression").
        ZStack {
            if setupComplete {
                shell
            } else {
                // Start Watching fades the landing away over the home, which mounts under it at once.
                SetupLandingHost { withAnimation(.easeInOut(duration: 0.8)) { setupComplete = true } }
                    .ignoresSafeArea()
                    .zIndex(1)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    // Store the key, so connecting a source here can't flip the unset default.
                    .onAppear { setupComplete = false }
            }
        }
        .onChange(of: hasAnySource) { _, has in
            if !has { setupComplete = false }
        }
        .task {
            // Start background preloading of Live TV data (low priority)
            LiveTVDataStore.shared.startBackgroundPreload()  // Remedia: the store itself, which the root view no longer holds.
        }
        .onReceive(LiveTVDataStore.shared.$sources) { liveTVSources = $0 }  // Remedia: the root view follows the store's sources alone.
        // onReceive, not onChange: with a player presented over the shell, onChange never
        // runs, so a link opened over a player was only seen after the player closed.
        .onReceive(deepLinkHandler.$pendingProviderLink.compactMap { $0 }.receive(on: DispatchQueue.main)) { link in
            guard deepLinkHandler.pendingProviderLink != nil else { return }  // already delivered
            deepLinkHandler.pendingProviderLink = nil
            presentReplacingStack { top in
                switch link.action {
                case .play: ProviderPlayer.play(link.item, fromBeginning: false,
                                                explicitStartOffset: link.startOffset, from: top, onDismiss: nil)
                case .detail: presentDetail(link.item, from: top)
                }
            }
        }
        // Remedia: tvOS asked the app for a search (`RemediaSiri`): the Search tab shows, over whatever was open, and its page types the words.
        // No `sidebarCollapseRequest`: it also throws away every page but Home's, the Search tab's own when that is the one open.
        .onReceive(RemediaSiri.searches) { _ in presentReplacingStack { _ in selectedTab = .search } }
        // Remedia: the related map's Home button. Whatever is open over the shell closes, as for a link, the Home tab shows, and a
        // sidebar that was open under it all (the Time Machine's, Journeys') closes: Menu in the open sidebar on Home leaves the app.
        // `remediaCloseRequest`, not `sidebarCollapseRequest`: that one also throws away every page but Home's, and takes the way back to a closed sidebar.
        .onReceive(RemediaRelatedMapViewController.homeAsked) { _ in presentReplacingStack { _ in selectedTab = .home; remediaCloseRequest += 1 } }
        .onAppear {
            MusicNowPlayingViewController.installPresenter()
            applyDebugLaunchTab()
            // Remedia: another Jellyfin user was entered. The app starts again at Home, with the sidebar closed.
            RemediaProfileGate.shared.onEntered = { selectedTab = .home; sidebarCollapseRequest += 1 }
        }
        // DEBUG: launch straight into a named library, e.g.
        // `xcrun simctl launch --setenv REMEDIA_OPEN_LIBRARY="TV Shows" ...`
        .onChange(of: serverStore.libraries.count) { _, _ in applyDebugLaunchTab() }
    }

    // MARK: - Tab Content

    /// Builds one tab's content view controller for the UIKit shell. UIKit
    /// surfaces mount directly: a hosting controller is not focusable in its
    /// first runloop turn and is rebuilt on every update of this view.
    private func contentViewController(for tab: SidebarTab) -> UIViewController {
        switch tab {
        case .favorites:
            return HomeViewController(mode: .favorites)
        case .playlists(let providerID):
            return HomeViewController(mode: .playlists(providerID: providerID))
        case .search:
            let search = SearchContainerViewController()
            search.onNestedChange = { [nestedNavState] isNested in
                nestedNavState.isNested = isNested
            }
            return search
        case .remediaCollections(let providerID, let libraryID):   // Remedia: a library's collections, as a page of their own
            if let page = RemediaCollectionsRow.page(providerID: providerID, libraryID: libraryID) { return page }
        case .providerLibrary(let providerID, let libraryID):
            // The library's page, through its provider.
            if let library = serverStore.libraries.first(where: { $0.providerID == providerID && $0.id == libraryID }) {
                if library.browsesByFolder {
                    return FolderLibraryViewController(title: library.title) {
                        (MediaProviderRegistry.shared.provider(for: library.providerID) as? any FolderProvider)
                            .map { ($0, library) }
                    }
                }
                if library.kind == .photos {
                    return PhotoLibraryViewController(title: library.title, source: PhotoListing.source(for: library))
                }
                if library.kind == .music {
                    return MusicLibraryViewController(libraryKey: library.id, title: library.title,
                                                      providerID: library.providerID)
                }
                return HomeViewController(mode: .library(key: library.settingsKey, title: library.title),
                                              providerLibrary: library)
            }
        default:
            break
        }
        return RootShellHostingController(rootView: AnyView(tabContent(for: tab)))
    }

    /// Settings tab content (`SettingsContainerViewController`).
    @ViewBuilder
    private var settingsTabContent: some View {
        UIKitSettingsContainer()
    }

    @ViewBuilder
    private func tabContent(for tab: SidebarTab) -> some View {
        // Gates are overlays, never if/else branches: a branch changes the
        // content's SwiftUI identity and rebuilds or orphans the UIKit home.
        Group {
            switch tab {
            case .account:
                Color.clear
            case .search:
                // Unreachable: `contentViewController(for:)` mounts
                // SearchContainerViewController directly. Kept so this switch
                // stays exhaustive over SidebarTab.
                Color.clear
            case .home:
                HomeRoot()
            case .providerLibrary:
                // Unreachable: mounted directly as a UIKit VC above. Kept so
                // this switch stays exhaustive over SidebarTab.
                Color.clear
            case .favorites, .playlists, .nowPlaying:
                // Unreachable: mounted directly as a UIKit VC above. Kept so
                // this switch stays exhaustive over SidebarTab.
                Color.clear
            case .remediaCollections: Color.clear   // Remedia: unreachable too, its page is mounted directly above
            case .remediaTimeMachine: Color.clear   // Remedia: never a tab, the row presents the Time Machine
            case .remediaJourneys: Color.clear   // Remedia: never a tab, the row presents the journeys
            case .liveTV(let sourceId):
                LiveTVContainerView(sourceIdFilter: sourceId)
            case .settings:
                settingsTabContent
            }
        }
        .focusScope(contentNamespace)
        .environment(\.nestedNavigationState, nestedNavState)
    }

    /// DEBUG: jump straight to a library named by the REMEDIA_OPEN_LIBRARY env
    /// var once libraries have loaded, so sim iteration skips the sidebar nav.
    private func applyDebugLaunchTab() {
        #if DEBUG
        // REMEDIA_SEARCH=<query>: the Search tab with that query typed.
        if !didApplyDebugLaunch, ProcessInfo.processInfo.environment["REMEDIA_SEARCH"] != nil {
            didApplyDebugLaunch = true
            selectedTab = .search
            return
        }
        #endif
        guard !didApplyDebugLaunch,
              let name = ProcessInfo.processInfo.environment["REMEDIA_OPEN_LIBRARY"] else { return }
        #if DEBUG
        if name == "Live TV" {
            didApplyDebugLaunch = true
            selectedTab = .liveTV(sourceId: nil)
            Task { await LiveMultiviewViewController.debugOpenIfRequested() }
            return
        }
        #endif
        guard let library = SidebarLibrary.current().first(where: { $0.item.title == name }) else { return }
        didApplyDebugLaunch = true
        selectedTab = library.item.tab
        #if DEBUG
        MusicPresenter.debugOpenIfRequested()
        #endif
    }

    private static func rootViewController() -> UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first else { return nil }
        return window.rootViewController
    }

    private static func topPresentedViewController() -> UIViewController? {
        guard var top = rootViewController() else { return nil }
        while let presented = top.presentedViewController { top = presented }
        return top
    }

    // MARK: - Deep Link Detail

    /// A deep link replaces whatever is presented: stacking it would leave a
    /// player running underneath.
    private func presentReplacingStack(_ present: @escaping (UIViewController) -> Void) {
        // A profile prompt came up while the link was resolving: it owns the screen.
        guard deepLinkHandler.isShellReady else { return }
        guard let root = Self.rootViewController() else { return }
        guard root.presentedViewController != nil else { return present(root) }
        root.dismiss(animated: false) { present(root) }
    }

    private func presentDetail(_ item: MediaItem, from top: UIViewController) {
        if item.kind == .season {
            top.present(SeasonDetailViewController(season: item), animated: true)
        } else if item.kind == .episode {
            let page = MediaItemDetailPageViewController(
                item: item,
                seriesTitle: nil,
                onPlay: { episode, sourceID in
                    // Close the page first so the player isn't presented underneath it.
                    top.dismiss(animated: true) {
                        playDeepLinkItem(episode, sourceID: sourceID)
                    }
                })
            top.present(page, animated: true)
        } else {
            let detail = PreviewCarouselViewController(
                items: [item],
                selectedIndex: 0,
                sourceFrame: .zero,
                sourceTarget: nil,
                standaloneDetail: true,
                onDismiss: { _ in })
            top.present(detail, animated: true)
        }
    }

    /// Play a title surfaced by the detail page.
    private func playDeepLinkItem(_ item: MediaItem, sourceID: String? = nil) {
        guard let top = Self.topPresentedViewController() else { return }
        ProviderPlayer.play(item, fromBeginning: false, sourceID: sourceID, from: top, onDismiss: nil)
    }
}

/// The setup landing, standing in for the shell until the user finishes it.
private struct SetupLandingHost: UIViewControllerRepresentable {
    let onDone: () -> Void

    func makeUIViewController(context: Context) -> SetupLandingViewController {
        let vc = SetupLandingViewController()
        vc.onDone = onDone
        return vc
    }
    func updateUIViewController(_ vc: SetupLandingViewController, context: Context) {}
}
