// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSidebarSwitches.swift
//  Remedia
//
//  What decides which rows stand under a movie library in a sidebar: the libraries that have a
//  collection (`RemediaCollectionsStore`), the Collections and Time Machine switches
//  (`RemediaSidebarSwitch`) and where the journeys are reached from (`RemediaJourneyPlace`).
//  Shared by every app that draws such a sidebar.
//

import Foundation
import Observation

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

/// Where the journeys are reached from: a row under Movies in the sidebar, or a row of cards on
/// the Search page. The Apple TV's, not a user's, and not carried by iCloud.
@MainActor
@Observable
final class RemediaJourneyPlace {
    static let shared = RemediaJourneyPlace()
    nonisolated static let key = "remediaJourneysInSidebar"

    /// Settings, Appearance, Journeys in Sidebar. On unless switched off.
    var inSidebar: Bool {
        didSet {
            guard inSidebar != oldValue else { return }
            defaults.set(inSidebar, forKey: Self.key)
            // The Search page at rest gains its row, or loses it, while it stands drawn.
            NotificationCenter.default.post(name: RemediaGenreStore.changedNotification, object: nil)
        }
    }
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        inSidebar = defaults.object(forKey: Self.key) as? Bool ?? true
    }
}
