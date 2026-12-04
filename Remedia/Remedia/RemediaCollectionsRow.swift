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
