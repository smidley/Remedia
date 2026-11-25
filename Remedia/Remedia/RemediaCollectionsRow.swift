// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCollectionsRow.swift
//  Remedia
//
//  The sidebar's Collections row, under a movie library that has collections. The sidebar
//  builds its rows as before. `added` puts ours under its library's where
//  the rows reach the sidebar, and `page` is what the row opens: the app's library page over
//  the library's collections (`RemediaLibraryCollections`). The row, and the Time Machine's
//  beside it, can each be switched off in Settings (`RemediaSidebarSwitch`).
//

import Observation
import UIKit

/// Which libraries have a collection. Asked of each server as a count when the sidebar's
/// libraries change, and kept on disk, so the row is there at the next start before the server
/// has answered again.
@MainActor
@Observable
final class RemediaCollectionsStore {
    static let shared = RemediaCollectionsStore()
    static let key = "remediaLibrariesWithCollections"
    /// How long an answer stands. A library can gain its first collection, or lose its last,
    /// while the app stays open, which an Apple TV app does for days.
    static let stands: TimeInterval = 600

    /// The settings keys of the libraries that have at least one collection.
    var having: Set<String> {
        didSet { if having != oldValue { defaults.set(having.sorted(), forKey: RemediaProfiles.scoped(Self.key)) } }
    }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var lastAsked: [MediaLibrary] = []
    @ObservationIgnored private var askedAt = Date.distantPast

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Each saved user's under a key of its own; the first user's under the key the app has always used.
        having = Set(defaults.stringArray(forKey: RemediaProfiles.scoped(Self.key)) ?? [])
    }

    /// Asks about `libraries` when they are not the ones asked about last, or when that answer
    /// is older than `stands`: the sidebar is built many times over, and its libraries change a
    /// few times in a run.
    func ask(_ libraries: [MediaLibrary], now: Date = Date()) {
        guard libraries != lastAsked || now.timeIntervalSince(askedAt) > Self.stands else { return }
        (lastAsked, askedAt) = (libraries, now)
        Task { await refresh(libraries) }
    }

    /// A switch of profile: the rows were the user's before, and the next ask is sent at once.
    func forget() {
        lastAsked = []
        askedAt = .distantPast
        having = []
    }

    /// A Jellyfin server's movie libraries are asked whether they have a collection. A library
    /// whose server does not answer keeps its row, or its lack of one.
    func refresh(_ libraries: [MediaLibrary]) async {
        for library in libraries where RemediaLibraryCollections.kinds.contains(library.kind) {
            guard let server = MediaProviderRegistry.shared.provider(for: library.providerID) as? JellyfinProvider,
                  let has = try? await server.remediaHasCollections(in: library),
                  // An answer for a sign-in that is no longer the app's (another user's profile was entered) is dropped.
                  MediaProviderRegistry.shared.provider(for: library.providerID) as? JellyfinProvider === server else { continue }
            if has { having.insert(library.settingsKey) } else { having.remove(library.settingsKey) }
        }
    }
}

/// Whether a row set in under a movie library is listed in the sidebar: Settings, Appearance,
/// Collections in Sidebar and Time Machine in Sidebar. The Apple TV's, not a user's, and not
/// carried by iCloud. The journeys have a switch of their own (`RemediaJourneyPlace`), since
/// theirs also says where else they are reached from.
@MainActor
@Observable
final class RemediaSidebarSwitch {
    static let collections = RemediaSidebarSwitch(key: "remediaCollectionsInSidebar")
    static let timeMachine = RemediaSidebarSwitch(key: "remediaTimeMachineInSidebar")

    let key: String
    /// On unless switched off. Its reader is where the sidebar's rows are made (`RemediaCollectionsRow.added`),
    /// which the root view does as it draws itself: a change draws the sidebar again at once.
    var isOn: Bool {
        didSet { if isOn != oldValue { defaults.set(isOn, forKey: key) } }
    }
    @ObservationIgnored private let defaults: UserDefaults

    init(key: String, defaults: UserDefaults = .standard) {
        self.key = key
        self.defaults = defaults
        isOn = defaults.object(forKey: key) as? Bool ?? true
    }
}

@MainActor
enum RemediaCollectionsRow {
    static let icon = "square.stack"
    /// How far the row's icon and name are set in from a library's.
    static let indent: CGFloat = 26

    /// The sidebar's rows, with a Collections row under each library that has collections. The
    /// one call for it is where the rows reach the sidebar, and it is also what asks the servers.
    static func added(to sections: [ShellSidebarSection]) -> [ShellSidebarSection] {
        let store = RemediaCollectionsStore.shared
        let visible = ServerDataStore.shared.visibleLibraries
        store.ask(visible)
        let movies = Set(visible.filter { $0.kind == .movies }.map(\.settingsKey))
        // The journeys are made of every film library the sidebar shows, and their row stands under the first.
        let journeys = RemediaJourneyPlace.shared.inSidebar ? visible.first { $0.kind == .movies }?.settingsKey : nil
        // A row that is switched off stands under no library. The servers are still asked which libraries have
        // collections, so the row is back at once when it is switched on.
        return added(to: sections, under: RemediaSidebarSwitch.collections.isOn ? store.having : [],
                     timeMachineLibraries: RemediaSidebarSwitch.timeMachine.isOn ? movies : [], journeysLibrary: journeys)
    }

    /// Child rows follow their parent through reordering and hiding. Collections keeps the first slot, and the
    /// Journeys row, while the journeys are in the sidebar (`RemediaJourneyPlace`), the last. The line that joins
    /// a library to its rows is worked out from the rows that are listed, so it is right with any of them left out.
    static func added(to sections: [ShellSidebarSection], under libraries: Set<String>,
                      timeMachineLibraries: Set<String> = [], journeysLibrary: String? = nil) -> [ShellSidebarSection] {
        guard !libraries.isEmpty || !timeMachineLibraries.isEmpty || journeysLibrary != nil else { return sections }
        return sections.map { section in
            ShellSidebarSection(title: section.title, items: section.items.flatMap { item -> [ShellSidebarItem] in
                guard case .providerLibrary(let providerID, let libraryID) = item.tab else { return [item] }
                let key = "\(providerID)/\(libraryID)"
                var rows = [item]
                if libraries.contains(key) {
                    rows.append(ShellSidebarItem(tab: .remediaCollections(providerID: providerID, libraryID: libraryID),
                                                 title: String(localized: "Collections"), icon: icon))
                }
                if timeMachineLibraries.contains(key) {
                    rows.append(ShellSidebarItem(tab: .remediaTimeMachine(providerID: providerID, libraryID: libraryID),
                                                 title: String(localized: "Time Machine"), icon: "clock.arrow.circlepath"))
                }
                if journeysLibrary == key {
                    rows.append(ShellSidebarItem(tab: .remediaJourneys, title: String(localized: "Journeys"), icon: RemediaJourneyPages.icon))
                }
                // A library with rows set in under it is joined to them by a line (`RemediaSidebarBranch`). Each of
                // its rows says where it stands on that line: the library's own first, and the last where it ends.
                guard rows.count > 1 else { return rows }
                for index in rows.indices {
                    let part: RemediaSidebarBranch.Part = index == 0 ? .start : index == rows.count - 1 ? .end : .through
                    rows[index].remediaBranch = RemediaSidebarBranch.Place(library: item.tab, part: part)
                }
                return rows
            })
        }
    }

    /// Whether `tab` is the Collections page of a library the sidebar no longer shows: hidden in
    /// Settings or from the row's menu, or gone from its server. The page then gives way to Home,
    /// as the library's own page does.
    static func isGone(_ tab: SidebarTab, from libraries: [MediaLibrary]) -> Bool {
        guard case .remediaCollections(let providerID, let libraryID) = tab else { return false }
        return !libraries.contains { $0.providerID == providerID && $0.id == libraryID }
    }

    /// The row's page, nil when its library is gone.
    static func page(providerID: String, libraryID: String) -> UIViewController? {
        ServerDataStore.shared.libraries.first { $0.providerID == providerID && $0.id == libraryID }.flatMap(page(for:))
    }

    /// The app's library page over `library`'s collections.
    static func page(for library: MediaLibrary) -> UIViewController? {
        let collections = RemediaLibraryCollections.library(of: library)
        RemediaCollectionsLists.shared.forget(RemediaLibraryCollections.key(of: collections))
        return HomeViewController(mode: .library(key: collections.settingsKey, title: collections.title),
                                      providerLibrary: collections)
    }

    /// Sets a child row's icon and name in under its library's. Called each time a row's
    /// cell is filled in: a cell is used again for other rows. The first of `views` is the row's
    /// icon, under whose place the line that joins a child row to its library is drawn.
    static func setIn(_ views: [UIView], for item: ShellSidebarItem) {
        let isChild = switch item.tab {
        case .remediaCollections, .remediaTimeMachine, .remediaJourneys: true
        default: false
        }
        for view in views { view.transform = CGAffineTransform(translationX: isChild ? indent : 0, y: 0) }
        RemediaSidebarBranch.mark(item, under: views.first)
    }
}
